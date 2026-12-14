use std::collections::HashMap;
use std::fs::{self, File};
use std::path::{Component, Path, PathBuf};

use quick_xml::Reader;
use quick_xml::events::Event;
use serde::{Deserialize, Serialize};
use zip::ZipArchive;

use crate::error::{HuefinError, HuefinResult};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EpubSpineItem {
    pub id: String,
    pub href: String,
    pub resolved_path: String,
    pub media_type: String,
    pub title: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EpubBook {
    pub book_id: String,
    pub title: String,
    pub spine: Vec<EpubSpineItem>,
}

fn safe_book_dir_name(book_id: &str) -> String {
    book_id
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect()
}

pub fn sanitize_rel_path(rel: &str) -> Option<PathBuf> {
    let mut out = PathBuf::new();
    for comp in Path::new(rel).components() {
        match comp {
            Component::Normal(p) => out.push(p),
            Component::CurDir => {}
            Component::ParentDir | Component::RootDir | Component::Prefix(_) => return None,
        }
    }
    if out.as_os_str().is_empty() {
        None
    } else {
        Some(out)
    }
}

pub fn extract_if_needed(
    epub_path: &Path,
    book_cache_dir: &Path,
    book_id: &str,
) -> HuefinResult<PathBuf> {
    let dest = book_cache_dir.join(safe_book_dir_name(book_id));
    let marker = dest.join(".extracted");
    if marker.exists() {
        return Ok(dest);
    }
    fs::create_dir_all(&dest)?;

    let file = File::open(epub_path)?;
    let mut archive =
        ZipArchive::new(file).map_err(|e| HuefinError::Message(format!("Invalid EPUB: {e}")))?;

    for i in 0..archive.len() {
        let mut entry = archive
            .by_index(i)
            .map_err(|e| HuefinError::Message(format!("EPUB entry error: {e}")))?;
        let entry_name = entry
            .name()
            .map_err(|e| HuefinError::Message(format!("Invalid EPUB entry name: {e}")))?
            .into_owned();
        let Some(rel) = sanitize_rel_path(&entry_name) else {
            return Err(HuefinError::Message(format!(
                "Unsafe zip path in EPUB: {entry_name}"
            )));
        };
        let target = dest.join(rel);
        if entry.is_dir() {
            fs::create_dir_all(&target)?;
        } else {
            if let Some(parent) = target.parent() {
                fs::create_dir_all(parent)?;
            }
            let mut out = File::create(&target)?;
            std::io::copy(&mut entry, &mut out)?;
        }
    }
    fs::write(&marker, b"ok")?;
    Ok(dest)
}

pub fn open_epub(epub_path: &Path, book_cache_dir: &Path, book_id: &str) -> HuefinResult<EpubBook> {
    let root = extract_if_needed(epub_path, book_cache_dir, book_id)?;
    let container_path = root.join("META-INF").join("container.xml");
    let container_xml = fs::read_to_string(&container_path)
        .map_err(|e| HuefinError::Message(format!("Missing EPUB container.xml: {e}")))?;

    let opf_rel = parse_container_opf(&container_xml)
        .ok_or_else(|| HuefinError::Message("EPUB container.xml missing rootfile".into()))?;
    let safe_opf_rel = sanitize_rel_path(&opf_rel)
        .ok_or_else(|| HuefinError::Message("Invalid OPF path in container.xml".into()))?;
    let opf_path = root.join(&safe_opf_rel);
    let opf_dir = safe_opf_rel
        .parent()
        .map(|p| p.to_path_buf())
        .unwrap_or_default();

    let opf_xml = fs::read_to_string(&opf_path)
        .map_err(|e| HuefinError::Message(format!("Failed to read OPF package: {e}")))?;
    let (title, spine) = parse_opf(&opf_xml, &opf_dir)?;

    Ok(EpubBook {
        book_id: book_id.to_string(),
        title: title.unwrap_or_else(|| "Untitled Book".into()),
        spine,
    })
}

pub fn read_asset(
    book_cache_dir: &Path,
    book_id: &str,
    rel_path: &str,
) -> HuefinResult<(Vec<u8>, &'static str)> {
    let root = book_cache_dir.join(safe_book_dir_name(book_id));
    let safe_rel = sanitize_rel_path(rel_path).ok_or(HuefinError::Forbidden)?;
    let full = root.join(safe_rel);
    let canon_root = root.canonicalize()?;
    let canon_full = full.canonicalize()?;
    if !canon_full.starts_with(&canon_root) {
        return Err(HuefinError::Forbidden);
    }
    let bytes = fs::read(&canon_full)?;
    let mime = mime_from_ext(&canon_full);
    Ok((bytes, mime))
}

fn parse_container_opf(xml: &str) -> Option<String> {
    let mut reader = Reader::from_str(xml);
    let mut buf = Vec::new();
    loop {
        match reader.read_event_into(&mut buf) {
            Ok(Event::Start(ref e)) | Ok(Event::Empty(ref e)) => {
                if e.local_name().as_ref() == "rootfile" {
                    for attr in e.attributes().flatten() {
                        if attr.key.as_ref() == "full-path"
                            && let Ok(val) =
                                attr.normalized_value(quick_xml::XmlVersion::Implicit1_0)
                        {
                            return Some(val.into_owned());
                        }
                    }
                }
            }
            Ok(Event::Eof) | Err(_) => break,
            _ => {}
        }
        buf.clear();
    }
    None
}

#[derive(Debug, Clone)]
struct ManifestItem {
    href: String,
    media_type: String,
}

fn parse_opf(xml: &str, opf_dir: &Path) -> HuefinResult<(Option<String>, Vec<EpubSpineItem>)> {
    let mut reader = Reader::from_str(xml);
    let mut buf = Vec::new();
    let mut in_title = false;
    let mut title: Option<String> = None;

    let mut manifest: HashMap<String, ManifestItem> = HashMap::new();
    let mut spine_refs: Vec<String> = Vec::new();

    loop {
        match reader.read_event_into(&mut buf) {
            Ok(Event::Start(ref e)) => {
                let local = e.local_name();
                if local.as_ref() == "title" {
                    in_title = true;
                } else if local.as_ref() == "item" {
                    collect_manifest_item(e, &mut manifest);
                } else if local.as_ref() == "itemref" {
                    collect_spine_ref(e, &mut spine_refs);
                }
            }
            Ok(Event::Empty(ref e)) => {
                let local = e.local_name();
                if local.as_ref() == "item" {
                    collect_manifest_item(e, &mut manifest);
                } else if local.as_ref() == "itemref" {
                    collect_spine_ref(e, &mut spine_refs);
                }
            }
            Ok(Event::Text(e)) if in_title && title.is_none() => {
                let s = e.as_ref().trim().to_string();
                if !s.is_empty() {
                    title = Some(s);
                }
            }
            Ok(Event::End(ref e)) if e.local_name().as_ref() == "title" => {
                in_title = false;
            }
            Ok(Event::Eof) => break,
            Err(e) => {
                return Err(HuefinError::Message(format!("OPF parse error: {e}")));
            }
            _ => {}
        }
        buf.clear();
    }

    let mut spine = Vec::new();
    for (idx, idref) in spine_refs.into_iter().enumerate() {
        if let Some(m) = manifest.get(&idref) {
            let joined = join_rel(opf_dir, &m.href);
            spine.push(EpubSpineItem {
                id: idref,
                href: m.href.clone(),
                resolved_path: joined,
                media_type: m.media_type.clone(),
                title: Some(format!("Section {}", idx + 1)),
            });
        }
    }
    Ok((title, spine))
}

fn collect_manifest_item(
    e: &quick_xml::events::BytesStart<'_>,
    manifest: &mut HashMap<String, ManifestItem>,
) {
    let mut id = None;
    let mut href = None;
    let mut media_type = None;
    for attr in e.attributes().flatten() {
        let key = attr.key.as_ref();
        if let Ok(val) = attr.normalized_value(quick_xml::XmlVersion::Implicit1_0) {
            match key {
                "id" => id = Some(val.into_owned()),
                "href" => href = Some(val.into_owned()),
                "media-type" => media_type = Some(val.into_owned()),
                _ => {}
            }
        }
    }
    if let (Some(id), Some(href)) = (id, href) {
        manifest.insert(
            id,
            ManifestItem {
                href,
                media_type: media_type.unwrap_or_else(|| "application/xhtml+xml".into()),
            },
        );
    }
}

fn collect_spine_ref(e: &quick_xml::events::BytesStart<'_>, refs: &mut Vec<String>) {
    for attr in e.attributes().flatten() {
        if attr.key.as_ref() == "idref"
            && let Ok(val) = attr.normalized_value(quick_xml::XmlVersion::Implicit1_0)
        {
            refs.push(val.into_owned());
        }
    }
}

fn join_rel(base: &Path, href: &str) -> String {
    let clean_href = href.split('#').next().unwrap_or(href);
    let mut out = PathBuf::from(base);
    for comp in Path::new(clean_href).components() {
        match comp {
            Component::Normal(p) => out.push(p),
            Component::ParentDir => {
                out.pop();
            }
            Component::CurDir | Component::RootDir | Component::Prefix(_) => {}
        }
    }
    out.to_string_lossy().replace('\\', "/")
}

fn mime_from_ext(path: &Path) -> &'static str {
    match path
        .extension()
        .and_then(|s| s.to_str())
        .map(str::to_ascii_lowercase)
        .as_deref()
    {
        Some("xhtml") | Some("html") | Some("htm") => "application/xhtml+xml",
        Some("css") => "text/css",
        Some("js") => "text/javascript",
        Some("svg") => "image/svg+xml",
        Some("png") => "image/png",
        Some("jpg") | Some("jpeg") => "image/jpeg",
        Some("webp") => "image/webp",
        Some("gif") => "image/gif",
        Some("woff2") => "font/woff2",
        Some("woff") => "font/woff",
        Some("ttf") | Some("otf") => "font/ttf",
        _ => "application/octet-stream",
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;
    use zip::write::SimpleFileOptions;

    #[test]
    fn rejects_zip_slip_paths() {
        assert!(sanitize_rel_path("../etc/passwd").is_none());
        assert!(sanitize_rel_path("/abs/path").is_none());
        assert!(sanitize_rel_path("OEBPS/ch1.xhtml").is_some());
    }

    #[test]
    fn parses_synthetic_epub_container_and_spine() {
        let epub_file = tempfile::NamedTempFile::new().unwrap();
        {
            let mut zw = zip::ZipWriter::new(epub_file.reopen().unwrap());
            let opts = SimpleFileOptions::default();
            zw.start_file("META-INF/container.xml", opts).unwrap();
            zw.write_all(br#"<?xml version="1.0"?><container version="1.0"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#).unwrap();
            zw.start_file("OEBPS/content.opf", opts).unwrap();
            zw.write_all(br#"<?xml version="1.0"?><package xmlns:dc="http://purl.org/dc/elements/1.1/"><metadata><dc:title>Test Novel</dc:title></metadata><manifest><item id="c1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="c1"/></spine></package>"#).unwrap();
            zw.start_file("OEBPS/text/ch1.xhtml", opts).unwrap();
            zw.write_all(b"<html><body>Hello</body></html>").unwrap();
            zw.finish().unwrap();
        }
        let cache = tempfile::tempdir().unwrap();
        let book = open_epub(epub_file.path(), cache.path(), "book1").unwrap();
        assert_eq!(book.title, "Test Novel");
        assert_eq!(book.spine.len(), 1);
        assert_eq!(book.spine[0].resolved_path, "OEBPS/text/ch1.xhtml");
        let (bytes, mime) = read_asset(cache.path(), "book1", "OEBPS/text/ch1.xhtml").unwrap();
        assert_eq!(mime, "application/xhtml+xml");
        assert!(String::from_utf8_lossy(&bytes).contains("Hello"));
    }
}
