use std::collections::{BTreeMap, HashMap, HashSet};

use serde::{Deserialize, Serialize};

use crate::error::HuefinResult;
use crate::jellyfin::client::JellyfinClient;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum StudioKind {
    Studio,
    Network,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StudioMember {
    pub id: String,
    pub name: String,
    pub count: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StudioArt {
    pub kind: String,
    pub item_id: String,
    pub tag: String,
    pub image_url: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StudioBrand {
    pub id: String,
    pub name: String,
    pub kind: StudioKind,
    pub members: Vec<StudioMember>,
    pub studio_ids: String,
    pub movie_count: i32,
    pub show_count: i32,
    pub total: i32,
    pub count_text: String,
    pub hues: (i32, i32),
    pub art: Option<StudioArt>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StudioTag {
    #[serde(alias = "Name")]
    pub name: Option<String>,
    #[serde(alias = "Id")]
    pub id: Option<String>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StudioTaggedItem {
    #[serde(alias = "Id")]
    pub id: String,
    #[serde(rename = "type", alias = "Type")]
    pub item_type: Option<String>,
    #[serde(alias = "Studios")]
    pub studios: Option<Vec<StudioTag>>,
    #[serde(alias = "BackdropImageTags")]
    pub backdrop_image_tags: Option<Vec<String>>,
    #[serde(alias = "CommunityRating")]
    pub community_rating: Option<f64>,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
struct StudioIndexResult {
    #[serde(default, alias = "Items")]
    items: Vec<StudioTaggedItem>,
}

#[derive(Debug, Clone, Default)]
pub struct StudioImages {
    pub thumb: Option<String>,
    pub primary: Option<String>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct StudioImageEntry {
    #[serde(alias = "Id")]
    id: String,
    #[serde(alias = "ImageTags")]
    image_tags: Option<BTreeMap<String, String>>,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
struct StudioImagesResult {
    #[serde(default, alias = "Items")]
    items: Vec<StudioImageEntry>,
}

pub const AUTO_THRESHOLD: i32 = 10;

pub const CATALOG: &[(&str, StudioKind, &[&str])] = &[
    (
        "Disney",
        StudioKind::Studio,
        &[
            "Walt Disney Pictures",
            "Walt Disney Animation Studios",
            "Walt Disney Feature Animation",
            "Walt Disney Productions",
            "Disneytoon Studios",
            "Disney Television Animation",
            "Walt Disney Studios",
        ],
    ),
    (
        "Pixar",
        StudioKind::Studio,
        &["Pixar", "Pixar Animation Studios"],
    ),
    (
        "Marvel",
        StudioKind::Studio,
        &[
            "Marvel Studios",
            "Marvel Entertainment",
            "Marvel Animation",
            "Marvel Television",
            "Marvel Enterprises",
        ],
    ),
    (
        "Star Wars",
        StudioKind::Studio,
        &["Lucasfilm Ltd.", "Lucasfilm", "Lucasfilm Animation"],
    ),
    (
        "DC",
        StudioKind::Studio,
        &[
            "DC",
            "DC Comics",
            "DC Entertainment",
            "DC Studios",
            "DC Films",
        ],
    ),
    (
        "Warner Bros.",
        StudioKind::Studio,
        &[
            "Warner Bros. Pictures",
            "Warner Bros.",
            "Warner Bros. Animation",
            "Warner Bros. Television",
            "Warner Bros. Pictures Animation",
            "New Line Cinema",
            "Castle Rock Entertainment",
        ],
    ),
    (
        "DreamWorks",
        StudioKind::Studio,
        &[
            "DreamWorks Animation",
            "DreamWorks Pictures",
            "DreamWorks",
            "DreamWorks SKG",
        ],
    ),
    (
        "Universal",
        StudioKind::Studio,
        &[
            "Universal Pictures",
            "Universal Television",
            "Universal Studios",
            "Focus Features",
        ],
    ),
    (
        "Illumination",
        StudioKind::Studio,
        &["Illumination", "Illumination Entertainment"],
    ),
    (
        "Sony",
        StudioKind::Studio,
        &[
            "Columbia Pictures",
            "Sony Pictures",
            "Sony Pictures Animation",
            "Sony Pictures Television",
            "TriStar Pictures",
            "Screen Gems",
            "Sony Pictures Classics",
        ],
    ),
    (
        "20th Century",
        StudioKind::Studio,
        &[
            "20th Century Fox",
            "20th Century Studios",
            "20th Century Fox Animation",
            "Twentieth Century Fox",
            "Fox Searchlight Pictures",
            "Searchlight Pictures",
            "Blue Sky Studios",
        ],
    ),
    (
        "Paramount",
        StudioKind::Studio,
        &[
            "Paramount Pictures",
            "Paramount Animation",
            "Paramount Television",
            "Paramount Players",
        ],
    ),
    (
        "Lionsgate",
        StudioKind::Studio,
        &["Lionsgate", "Lions Gate Films", "Summit Entertainment"],
    ),
    (
        "MGM",
        StudioKind::Studio,
        &[
            "Metro-Goldwyn-Mayer",
            "United Artists",
            "Amazon MGM Studios",
            "MGM",
        ],
    ),
    ("A24", StudioKind::Studio, &["A24"]),
    ("Studio Ghibli", StudioKind::Studio, &["Studio Ghibli"]),
    (
        "James Bond",
        StudioKind::Studio,
        &["EON Productions", "Eon Productions", "Danjaq"],
    ),
    (
        "Legendary",
        StudioKind::Studio,
        &["Legendary Pictures", "Legendary Entertainment"],
    ),
    ("Laika", StudioKind::Studio, &["Laika", "LAIKA"]),
    (
        "Aardman",
        StudioKind::Studio,
        &["Aardman", "Aardman Animations"],
    ),
    ("Blumhouse", StudioKind::Studio, &["Blumhouse Productions"]),
    (
        "Disney Channel",
        StudioKind::Network,
        &[
            "Disney Channel",
            "Disney Junior",
            "Disney XD",
            "Toon Disney",
        ],
    ),
    ("Disney+", StudioKind::Network, &["Disney+"]),
    ("Netflix", StudioKind::Network, &["Netflix"]),
    ("Apple TV", StudioKind::Network, &["Apple TV", "Apple TV+"]),
    (
        "HBO",
        StudioKind::Network,
        &["HBO", "HBO Max", "Max", "Cinemax"],
    ),
    (
        "Prime Video",
        StudioKind::Network,
        &[
            "Prime Video",
            "Amazon",
            "Amazon Prime Video",
            "Amazon Studios",
            "Freevee",
        ],
    ),
    ("Hulu", StudioKind::Network, &["Hulu"]),
    ("Peacock", StudioKind::Network, &["Peacock"]),
    (
        "Paramount+",
        StudioKind::Network,
        &["Paramount+", "CBS All Access"],
    ),
    (
        "Cartoon Network",
        StudioKind::Network,
        &["Cartoon Network", "Cartoon Network Studios", "Boomerang"],
    ),
    (
        "Adult Swim",
        StudioKind::Network,
        &["Adult Swim", "[adult swim]", "Williams Street"],
    ),
    (
        "Nickelodeon",
        StudioKind::Network,
        &[
            "Nickelodeon",
            "Nickelodeon Animation Studio",
            "Nickelodeon Productions",
            "Nick Jr.",
            "Nicktoons",
            "Nick at Nite",
            "Nickelodeon Movies",
        ],
    ),
    ("PBS", StudioKind::Network, &["PBS", "PBS Kids", "PBS KIDS"]),
    ("NBC", StudioKind::Network, &["NBC"]),
    ("ABC", StudioKind::Network, &["ABC", "ABC Family"]),
    ("CBS", StudioKind::Network, &["CBS"]),
    (
        "FOX",
        StudioKind::Network,
        &[
            "FOX",
            "Fox Broadcasting Company",
            "Fox",
            "20th Television",
            "20th Century Fox Television",
        ],
    ),
    (
        "FX",
        StudioKind::Network,
        &["FX", "FXX", "FX Productions", "FX Networks"],
    ),
    ("Comedy Central", StudioKind::Network, &["Comedy Central"]),
    ("AMC", StudioKind::Network, &["AMC", "AMC+"]),
    ("Showtime", StudioKind::Network, &["Showtime"]),
    ("Starz", StudioKind::Network, &["Starz", "STARZ"]),
    (
        "BBC",
        StudioKind::Network,
        &["BBC", "BBC One", "BBC Two", "BBC Three", "BBC America"],
    ),
    ("Crunchyroll", StudioKind::Network, &["Crunchyroll"]),
    (
        "Syfy",
        StudioKind::Network,
        &["Syfy", "SyFy", "Sci-Fi Channel"],
    ),
    ("TBS", StudioKind::Network, &["TBS"]),
    ("TNT", StudioKind::Network, &["TNT"]),
    ("Freeform", StudioKind::Network, &["Freeform"]),
    ("MTV", StudioKind::Network, &["MTV"]),
    (
        "Discovery",
        StudioKind::Network,
        &["Discovery", "Discovery Channel", "Discovery+"],
    ),
];

pub const IGNORED: &[&str] = &[
    "tsgentertainment",
    "duneentertainment",
    "ratpacdunetentertainment",
    "ratpacentertainment",
    "domainentertainment",
    "villageroadshowpictures",
    "pascalpictures",
    "dentsu",
    "3artsentertainment",
    "heydayfilms",
    "syncopy",
    "amblinentertainment",
    "originalfilm",
    "scottfreeproductions",
    "planbentertainment",
    "relativitymedia",
    "regencyenterprises",
    "newregencypictures",
    "lightstormentertainment",
    "skydance",
    "skydancemedia",
    "bad robot",
    "badrobot",
    "imagineentertainment",
    "dualstarentertainment",
    "atlasentertainment",
    "nippontelevisionnetworkcorporation",
    "shueisha",
    "kodansha",
    "aniplex",
    "tohoanimation",
    "fujitelevision",
];

pub fn brand_key(s: &str) -> String {
    s.chars()
        .filter(|c| c.is_alphanumeric())
        .flat_map(|c| c.to_lowercase())
        .collect()
}

pub fn brand_hues(name: &str) -> (i32, i32) {
    let mut h: u32 = 7;
    for c in name.chars() {
        h = h.wrapping_mul(31).wrapping_add(c as u32);
    }
    let a = (h % 6) as i32;
    let b = ((a as u32 + 1 + ((h / 6) % 4)) % 6) as i32;
    (a, b)
}

pub fn build_brands(
    items: &[StudioTaggedItem],
    images: &HashMap<String, StudioImages>,
    client: Option<&JellyfinClient>,
) -> Vec<StudioBrand> {
    struct Tally {
        id: String,
        name: String,
        movies: i32,
        shows: i32,
    }
    let ignored_set: HashSet<&str> = IGNORED.iter().copied().collect();
    let mut tallies: HashMap<String, Tally> = HashMap::new();
    for item in items {
        let is_show = item.item_type.as_deref() == Some("Series");
        if let Some(tags) = item.studios.as_ref() {
            for tag in tags {
                let (Some(name), Some(id)) = (tag.name.as_deref(), tag.id.as_deref()) else {
                    continue;
                };
                if name.is_empty() {
                    continue;
                }
                let k = brand_key(name);
                let t = tallies.entry(k).or_insert_with(|| Tally {
                    id: id.to_string(),
                    name: name.to_string(),
                    movies: 0,
                    shows: 0,
                });
                if is_show {
                    t.shows += 1;
                } else {
                    t.movies += 1;
                }
            }
        }
    }

    let mut lookup: HashMap<String, (&str, StudioKind)> = HashMap::new();
    for (brand, kind, names) in CATALOG {
        for n in *names {
            lookup.insert(brand_key(n), (*brand, *kind));
        }
    }

    let mut groups: BTreeMap<String, (StudioKind, HashSet<String>)> = BTreeMap::new();
    for (k, t) in &tallies {
        if let Some((brand, kind)) = lookup.get(k) {
            groups
                .entry((*brand).to_string())
                .or_insert_with(|| (*kind, HashSet::new()))
                .1
                .insert(k.clone());
        } else if !ignored_set.contains(k.as_str()) && t.movies + t.shows >= AUTO_THRESHOLD {
            let kind = if t.shows > t.movies {
                StudioKind::Network
            } else {
                StudioKind::Studio
            };
            let mut set = HashSet::new();
            set.insert(k.clone());
            groups.insert(t.name.clone(), (kind, set));
        }
    }

    let mut out = Vec::new();
    for (brand, (kind, keys)) in groups {
        let mut movies = HashSet::new();
        let mut shows = HashSet::new();
        let mut titles = Vec::new();
        for item in items {
            let matches = item.studios.as_ref().is_some_and(|tags| {
                tags.iter()
                    .any(|t| keys.contains(&brand_key(t.name.as_deref().unwrap_or(""))))
            });
            if matches {
                if item.item_type.as_deref() == Some("Series") {
                    shows.insert(item.id.clone());
                } else {
                    movies.insert(item.id.clone());
                }
                titles.push(item);
            }
        }
        let mut members: Vec<StudioMember> = keys
            .iter()
            .filter_map(|k| tallies.get(k))
            .map(|t| StudioMember {
                id: t.id.clone(),
                name: t.name.clone(),
                count: t.movies + t.shows,
            })
            .collect();
        members.sort_by(|a, b| b.count.cmp(&a.count).then_with(|| a.name.cmp(&b.name)));

        let movie_count = movies.len() as i32;
        let show_count = shows.len() as i32;
        let total = movie_count + show_count;
        if total == 0 {
            continue;
        }
        let mut parts = Vec::new();
        if movie_count > 0 {
            parts.push(format!(
                "{movie_count} movie{}",
                if movie_count == 1 { "" } else { "s" }
            ));
        }
        if show_count > 0 {
            parts.push(format!(
                "{show_count} show{}",
                if show_count == 1 { "" } else { "s" }
            ));
        }
        let studio_ids = members
            .iter()
            .map(|m| m.id.as_str())
            .collect::<Vec<_>>()
            .join(",");
        let art = pick_art(kind, &members, &titles, images, client);
        let prefix = match kind {
            StudioKind::Studio => "studio",
            StudioKind::Network => "network",
        };
        out.push(StudioBrand {
            id: format!("{prefix}:{brand}"),
            hues: brand_hues(&brand),
            name: brand,
            kind,
            members,
            studio_ids,
            movie_count,
            show_count,
            total,
            count_text: parts.join(" · "),
            art,
        });
    }

    out.sort_by(|a, b| b.total.cmp(&a.total).then_with(|| a.name.cmp(&b.name)));
    out
}

fn pick_art(
    kind: StudioKind,
    members: &[StudioMember],
    titles: &[&StudioTaggedItem],
    images: &HashMap<String, StudioImages>,
    client: Option<&JellyfinClient>,
) -> Option<StudioArt> {
    let make_url = |art_kind: &str, item_id: &str, tag: &str| -> Option<String> {
        let c = client?;
        let img_type = match art_kind {
            "thumb" => "Thumb",
            "logo" => "Primary",
            _ => "Backdrop",
        };
        c.image_url(item_id, img_type, 600, Some(tag)).ok()
    };

    for m in members {
        if let Some(tag) = images.get(&m.id).and_then(|i| i.thumb.as_deref()) {
            return Some(StudioArt {
                image_url: make_url("thumb", &m.id, tag),
                kind: "thumb".into(),
                item_id: m.id.clone(),
                tag: tag.to_string(),
            });
        }
    }
    for m in members {
        if let Some(tag) = images.get(&m.id).and_then(|i| i.primary.as_deref()) {
            return Some(StudioArt {
                image_url: make_url("logo", &m.id, tag),
                kind: "logo".into(),
                item_id: m.id.clone(),
                tag: tag.to_string(),
            });
        }
    }
    let preferred = if kind == StudioKind::Network {
        "Series"
    } else {
        "Movie"
    };
    let best = titles
        .iter()
        .filter(|t| {
            t.backdrop_image_tags
                .as_ref()
                .is_some_and(|v| !v.is_empty())
        })
        .max_by(|a, b| {
            let p_a = if a.item_type.as_deref() == Some(preferred) {
                1
            } else {
                0
            };
            let p_b = if b.item_type.as_deref() == Some(preferred) {
                1
            } else {
                0
            };
            let r_a = a.community_rating.unwrap_or(0.0);
            let r_b = b.community_rating.unwrap_or(0.0);
            p_a.cmp(&p_b)
                .then_with(|| r_a.partial_cmp(&r_b).unwrap_or(std::cmp::Ordering::Equal))
                .then_with(|| a.id.cmp(&b.id))
        })?;
    let tag = best.backdrop_image_tags.as_ref()?.first()?.clone();
    Some(StudioArt {
        image_url: make_url("backdrop", &best.id, &tag),
        kind: "backdrop".into(),
        item_id: best.id.clone(),
        tag,
    })
}

pub async fn load_studio_catalog(client: &JellyfinClient) -> HuefinResult<Vec<StudioBrand>> {
    let uid = client.user_id.as_deref();
    let q_idx = [
        ("userId", uid),
        ("recursive", Some("true")),
        ("includeItemTypes", Some("Movie,Series")),
        ("fields", Some("Studios")),
        ("enableImageTypes", Some("Backdrop")),
        ("imageTypeLimit", Some("1")),
        ("enableUserData", Some("false")),
    ];
    let q_img = [
        ("userId", uid),
        ("includeItemTypes", Some("Movie,Series")),
        ("recursive", Some("true")),
        ("enableImageTypes", Some("Thumb,Primary")),
        ("enableUserData", Some("false")),
    ];
    let (idx_res, img_res) = tokio::join!(
        client.get::<StudioIndexResult>("Items", &q_idx),
        client.get::<StudioImagesResult>("Studios", &q_img),
    );
    let idx = idx_res?;
    let mut images = HashMap::new();
    if let Ok(ir) = img_res {
        for s in ir.items {
            if let Some(tags) = s.image_tags {
                let find = |k: &str| {
                    tags.get(k)
                        .or_else(|| {
                            tags.iter()
                                .find(|(tk, _)| tk.eq_ignore_ascii_case(k))
                                .map(|(_, v)| v)
                        })
                        .cloned()
                };
                let entry = StudioImages {
                    thumb: find("Thumb"),
                    primary: find("Primary"),
                };
                if entry.thumb.is_some() || entry.primary.is_some() {
                    images.insert(s.id, entry);
                }
            }
        }
    }
    Ok(build_brands(&idx.items, &images, Some(client)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn folds_disney_variants_and_splits_network_vs_studio() {
        let items = vec![
            StudioTaggedItem {
                id: "m1".into(),
                item_type: Some("Movie".into()),
                studios: Some(vec![StudioTag {
                    name: Some("Walt Disney Pictures".into()),
                    id: Some("st1".into()),
                }]),
                backdrop_image_tags: Some(vec!["tag1".into()]),
                community_rating: Some(8.2),
            },
            StudioTaggedItem {
                id: "m2".into(),
                item_type: Some("Movie".into()),
                studios: Some(vec![StudioTag {
                    name: Some("Walt Disney Animation Studios".into()),
                    id: Some("st2".into()),
                }]),
                backdrop_image_tags: None,
                community_rating: None,
            },
            StudioTaggedItem {
                id: "s1".into(),
                item_type: Some("Series".into()),
                studios: Some(vec![StudioTag {
                    name: Some("HBO Max".into()),
                    id: Some("st3".into()),
                }]),
                backdrop_image_tags: Some(vec!["tag3".into()]),
                community_rating: Some(9.0),
            },
        ];
        let brands = build_brands(&items, &HashMap::new(), None);
        let disney = brands.iter().find(|b| b.name == "Disney").unwrap();
        assert_eq!(disney.kind, StudioKind::Studio);
        assert_eq!(disney.movie_count, 2);
        assert_eq!(disney.art.as_ref().unwrap().item_id, "m1");
        let hbo = brands.iter().find(|b| b.name == "HBO").unwrap();
        assert_eq!(hbo.kind, StudioKind::Network);
        assert_eq!(hbo.show_count, 1);
    }
}
