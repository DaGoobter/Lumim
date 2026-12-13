use std::cmp::Ordering;
use std::fs::File;
use std::io::Read;
use std::path::Path;

use zip::ZipArchive;

use crate::cache::image_cache::mime_for_bytes;
use crate::error::{HuefinError, HuefinResult};

fn is_image_name(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    !lower.starts_with("__macosx/")
        && (lower.ends_with(".jpg")
            || lower.ends_with(".jpeg")
            || lower.ends_with(".png")
            || lower.ends_with(".webp")
            || lower.ends_with(".gif"))
}

pub fn natural_cmp(a: &str, b: &str) -> Ordering {
    let mut ia = a.chars().peekable();
    let mut ib = b.chars().peekable();

    loop {
        match (ia.peek(), ib.peek()) {
            (None, None) => return Ordering::Equal,
            (None, Some(_)) => return Ordering::Less,
            (Some(_), None) => return Ordering::Greater,
            (Some(&ca), Some(&cb)) if ca.is_ascii_digit() && cb.is_ascii_digit() => {
                let mut na = String::new();
                while let Some(&c) = ia.peek() {
                    if c.is_ascii_digit() {
                        na.push(c);
                        ia.next();
                    } else {
                        break;
                    }
                }
                let mut nb = String::new();
                while let Some(&c) = ib.peek() {
                    if c.is_ascii_digit() {
                        nb.push(c);
                        ib.next();
                    } else {
                        break;
                    }
                }
                let ta = na.trim_start_matches('0');
                let tb = nb.trim_start_matches('0');
                let ord = ta
                    .len()
                    .cmp(&tb.len())
                    .then_with(|| ta.cmp(tb))
                    .then_with(|| na.len().cmp(&nb.len()));
                if ord != Ordering::Equal {
                    return ord;
                }
            }
            (Some(&ca), Some(&cb)) => {
                ia.next();
                ib.next();
                let la = ca.to_ascii_lowercase();
                let lb = cb.to_ascii_lowercase();
                let ord = la.cmp(&lb).then_with(|| ca.cmp(&cb));
                if ord != Ordering::Equal {
                    return ord;
                }
            }
        }
    }
}

pub fn list_pages(cbz_path: &Path) -> HuefinResult<Vec<String>> {
    let file = File::open(cbz_path)?;
    let mut archive =
        ZipArchive::new(file).map_err(|e| HuefinError::Message(format!("Invalid CBZ: {e}")))?;
    let mut names = Vec::new();
    for i in 0..archive.len() {
        let entry = archive
            .by_index(i)
            .map_err(|e| HuefinError::Message(format!("CBZ entry error: {e}")))?;
        if entry.is_dir() {
            continue;
        }
        let name = entry
            .name()
            .map_err(|e| HuefinError::Message(format!("Invalid CBZ entry name: {e}")))?
            .into_owned();
        if is_image_name(&name) {
            names.push(name);
        }
    }
    names.sort_by(|a, b| natural_cmp(a, b));
    Ok(names)
}

pub fn read_page(cbz_path: &Path, entry_name: &str) -> HuefinResult<(Vec<u8>, &'static str)> {
    let file = File::open(cbz_path)?;
    let mut archive =
        ZipArchive::new(file).map_err(|e| HuefinError::Message(format!("Invalid CBZ: {e}")))?;
    let mut entry = archive
        .by_name(entry_name)
        .map_err(|_| HuefinError::NotFound)?;
    let mut bytes = Vec::with_capacity(entry.size() as usize);
    entry.read_to_end(&mut bytes)?;
    let mime = mime_for_bytes(&bytes);
    Ok((bytes, mime))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;
    use zip::write::SimpleFileOptions;

    #[test]
    fn lists_cbz_pages_in_natural_order_and_reads_bytes() {
        let tmp = tempfile::NamedTempFile::new().unwrap();
        {
            let mut zw = zip::ZipWriter::new(tmp.reopen().unwrap());
            let opts = SimpleFileOptions::default();
            zw.start_file("page10.png", opts).unwrap();
            zw.write_all(&[0x89, 0x50, 0x4E, 0x47, 10]).unwrap();
            zw.start_file("page2.png", opts).unwrap();
            zw.write_all(&[0x89, 0x50, 0x4E, 0x47, 2]).unwrap();
            zw.start_file("page1.jpg", opts).unwrap();
            zw.write_all(&[0xFF, 0xD8, 0xFF, 1]).unwrap();
            zw.finish().unwrap();
        }
        let pages = list_pages(tmp.path()).unwrap();
        assert_eq!(pages, vec!["page1.jpg", "page2.png", "page10.png"]);

        let (bytes, mime) = read_page(tmp.path(), "page2.png").unwrap();
        assert_eq!(mime, "image/png");
        assert_eq!(bytes[4], 2);
    }
}
