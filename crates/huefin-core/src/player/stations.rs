use std::collections::HashSet;
use std::sync::{Arc, Mutex};

use chrono::{Datelike, Local, Timelike, Weekday};
use rand::seq::IndexedRandom;
use regex::Regex;
use serde::{Deserialize, Serialize};

use crate::jellyfin::client::JellyfinClient;
use crate::jellyfin::models::BaseItem;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QueueEntry {
    pub item: BaseItem,
    pub intro: Option<String>,
    /// You added it (Play Next / Add to Queue): it plays before the rest of the album or playlist.
    #[serde(default)]
    pub added: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StationInfo {
    pub id: String,
    pub name: String,
    pub subtitle: String,
}

pub fn built_in_stations() -> Vec<StationInfo> {
    vec![
        StationInfo {
            id: "dj".into(),
            name: "Huefin DJ".into(),
            subtitle: "Hosted mixes with spoken intros from your library".into(),
        },
        StationInfo {
            id: "heavy".into(),
            name: "Heavy Rotation".into(),
            subtitle: "Tracks you play the most".into(),
        },
        StationInfo {
            id: "favorites".into(),
            name: "Favorites Mix".into(),
            subtitle: "Shuffled favorites across your library".into(),
        },
        StationInfo {
            id: "throwbacks".into(),
            name: "Throwbacks".into(),
            subtitle: "Played tracks you haven't heard in a while".into(),
        },
        StationInfo {
            id: "discover".into(),
            name: "Discover".into(),
            subtitle: "Unplayed cuts waiting in your library".into(),
        },
        StationInfo {
            id: "shuffle".into(),
            name: "Shuffle All".into(),
            subtitle: "Everything in your music library".into(),
        },
    ]
}

const BEAT: &str = " [pause:0.2s] ";
const BREATH: &str = " [pause:0.4s] ";

const TRANSITIONS: &[&str] = &[
    "Alright.",
    "Okay, switching it up.",
    "Mm, okay.",
    "Alright, new direction.",
    "Let's change the mood a little.",
    "Okay, so.",
    "Keeping it moving.",
    "Right, next up.",
];

#[derive(Debug, Clone, Copy)]
enum DjSet {
    HeavyRotation,
    Favorite,
    Throwback,
    Discover,
}

impl DjSet {
    const ALL: [DjSet; 4] = [
        DjSet::HeavyRotation,
        DjSet::Favorite,
        DjSet::Throwback,
        DjSet::Discover,
    ];
}

#[derive(Debug, Clone)]
pub enum StationKind {
    Dj {
        library_id: Option<String>,
    },
    Radio {
        name: String,
        seed_id: String,
    },
    Mix {
        id: &'static str,
        name: &'static str,
        library_id: Option<String>,
        sort_by: &'static str,
        order: &'static str,
        filters: Option<&'static str>,
    },
}

pub struct ActiveStation {
    pub id: String,
    pub name: String,
    kind: StationKind,
    dj_turn: Arc<Mutex<usize>>,
    dj_greeted: Arc<Mutex<bool>>,
    radio_seed: Arc<Mutex<String>>,
}

impl ActiveStation {
    pub fn from_id(id: &str, library_id: Option<String>) -> Option<Self> {
        match id {
            "dj" => Some(Self {
                id: "dj".into(),
                name: "Huefin DJ".into(),
                kind: StationKind::Dj { library_id },
                dj_turn: Arc::new(Mutex::new(0)),
                dj_greeted: Arc::new(Mutex::new(false)),
                radio_seed: Arc::new(Mutex::new(String::new())),
            }),
            "heavy" => Some(Self::mix(
                "heavy",
                "Heavy Rotation",
                library_id,
                "PlayCount",
                "Descending",
                Some("IsPlayed"),
            )),
            "favorites" => Some(Self::mix(
                "favorites",
                "Favorites Mix",
                library_id,
                "Random",
                "Descending",
                Some("IsFavorite"),
            )),
            "throwbacks" => Some(Self::mix(
                "throwbacks",
                "Throwbacks",
                library_id,
                "DatePlayed",
                "Ascending",
                Some("IsPlayed"),
            )),
            "discover" => Some(Self::mix(
                "discover",
                "Discover",
                library_id,
                "Random",
                "Descending",
                Some("IsUnplayed"),
            )),
            "shuffle" => Some(Self::mix(
                "shuffle",
                "Shuffle All",
                library_id,
                "Random",
                "Descending",
                None,
            )),
            _ => None,
        }
    }

    pub fn radio(name: String, seed_id: String) -> Self {
        Self {
            id: format!("radio:{seed_id}"),
            name: name.clone(),
            kind: StationKind::Radio {
                name,
                seed_id: seed_id.clone(),
            },
            dj_turn: Arc::new(Mutex::new(0)),
            dj_greeted: Arc::new(Mutex::new(false)),
            radio_seed: Arc::new(Mutex::new(seed_id)),
        }
    }

    fn mix(
        id: &'static str,
        name: &'static str,
        library_id: Option<String>,
        sort_by: &'static str,
        order: &'static str,
        filters: Option<&'static str>,
    ) -> Self {
        Self {
            id: id.into(),
            name: name.into(),
            kind: StationKind::Mix {
                id,
                name,
                library_id,
                sort_by,
                order,
                filters,
            },
            dj_turn: Arc::new(Mutex::new(0)),
            dj_greeted: Arc::new(Mutex::new(false)),
            radio_seed: Arc::new(Mutex::new(String::new())),
        }
    }

    pub async fn refill(
        &self,
        client: &JellyfinClient,
        exclude: &HashSet<String>,
    ) -> Vec<QueueEntry> {
        match &self.kind {
            StationKind::Dj { library_id } => {
                self.refill_dj(client, library_id.as_deref(), exclude).await
            }
            StationKind::Radio { .. } => {
                let seed = self.radio_seed.lock().unwrap().clone();
                let picked: Vec<BaseItem> = client
                    .instant_mix(&seed, 50)
                    .await
                    .unwrap_or_default()
                    .into_iter()
                    .filter(|i| !exclude.contains(&i.id))
                    .take(25)
                    .collect();
                if let Some(last) = picked.last() {
                    *self.radio_seed.lock().unwrap() = last.id.clone();
                }
                picked
                    .into_iter()
                    .map(|item| QueueEntry {
                        item,
                        intro: None,
                        added: false,
                    })
                    .collect()
            }
            StationKind::Mix {
                library_id,
                sort_by,
                order,
                filters,
                ..
            } => {
                let mut pool: Vec<BaseItem> = client
                    .songs(library_id.as_deref(), sort_by, order, *filters, None, 80)
                    .await
                    .into_iter()
                    .filter(|i| !exclude.contains(&i.id))
                    .collect();
                if *sort_by != "Random" {
                    use rand::seq::SliceRandom;
                    let mut rng = rand::rng();
                    pool.shuffle(&mut rng);
                }
                pool.into_iter()
                    .take(25)
                    .map(|item| QueueEntry {
                        item,
                        intro: None,
                        added: false,
                    })
                    .collect()
            }
        }
    }

    async fn refill_dj(
        &self,
        client: &JellyfinClient,
        lib: Option<&str>,
        exclude: &HashSet<String>,
    ) -> Vec<QueueEntry> {
        for _attempt in 0..DjSet::ALL.len() {
            let kind = {
                let mut turn = self.dj_turn.lock().unwrap();
                let k = DjSet::ALL[*turn % DjSet::ALL.len()];
                *turn += 1;
                k
            };
            let pool = match kind {
                DjSet::HeavyRotation => {
                    client
                        .songs(lib, "PlayCount", "Descending", Some("IsPlayed"), None, 40)
                        .await
                }
                DjSet::Favorite => {
                    client
                        .songs(lib, "Random", "Descending", Some("IsFavorite"), None, 30)
                        .await
                }
                DjSet::Throwback => {
                    client
                        .songs(lib, "DatePlayed", "Ascending", Some("IsPlayed"), None, 40)
                        .await
                }
                DjSet::Discover => {
                    client
                        .songs(lib, "Random", "Descending", Some("IsUnplayed"), None, 30)
                        .await
                }
            };
            let avail: Vec<BaseItem> = pool
                .into_iter()
                .filter(|i| !exclude.contains(&i.id))
                .collect();
            let Some(seed) = avail.choose(&mut rand::rng()).cloned() else {
                continue;
            };
            let mut similar: Vec<BaseItem> = client
                .instant_mix(&seed.id, 40)
                .await
                .unwrap_or_default()
                .into_iter()
                .filter(|i| i.id != seed.id && !exclude.contains(&i.id))
                .take(12)
                .collect();
            {
                use rand::seq::SliceRandom;
                similar.shuffle(&mut rand::rng());
            }
            let mut set = vec![seed.clone()];
            set.extend(similar.into_iter().take(5));

            let mut parts = Vec::new();
            let first_greet = {
                let mut g = self.dj_greeted.lock().unwrap();
                if !*g {
                    *g = true;
                    true
                } else {
                    false
                }
            };
            if first_greet {
                parts.push(dj_greeting());
            } else if rand::random_range(0..3) > 0
                && let Some(t) = TRANSITIONS.choose(&mut rand::rng())
            {
                parts.push((*t).to_string());
            }
            parts.push(dj_intro(kind, &seed));
            let line = parts.join(BREATH);

            return set
                .into_iter()
                .enumerate()
                .map(|(i, item)| QueueEntry {
                    item,
                    intro: if i == 0 { Some(line.clone()) } else { None },
                    added: false,
                })
                .collect();
        }
        Vec::new()
    }
}

fn clean_title(raw: &str) -> String {
    let re = Regex::new(
        r"(?i)\s*[(\[][^)\]]*(version|remaster|edit|mix|mono|stereo|live|explicit|feat\.?)[^)\]]*[)\]]",
    )
    .unwrap();
    re.replace_all(raw, "").trim().to_string()
}

fn decade(year: i32) -> String {
    let d = (year / 10) * 10;
    match d {
        1950 => "the fifties".into(),
        1960 => "the sixties".into(),
        1970 => "the seventies".into(),
        1980 => "the eighties".into(),
        1990 => "the nineties".into(),
        2000 => "the two thousands".into(),
        _ => format!("{d}s"),
    }
}

fn dj_intro(kind: DjSet, seed: &BaseItem) -> String {
    let mut rng = rand::rng();
    let song = seed
        .name
        .as_deref()
        .map(clean_title)
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "this one".into());
    let artist = seed.artist_line().unwrap_or("someone you like");

    let reveals = [
        format!("Here's {artist},{BEAT}{song}."),
        format!("This is {song},{BEAT}from {artist}."),
        format!("{artist}.{BEAT}{song}."),
        format!("It's {song},{BEAT}by {artist}."),
    ];
    let setups: &[&str] = match kind {
        DjSet::HeavyRotation => &[
            "You've been playing this artist on repeat lately.",
            "We're going back to one you just can't stop playing.",
            "You know this one. You really, really know this one.",
            "Okay, this is basically your theme song at this point.",
        ],
        DjSet::Favorite => &[
            "Here's one you hearted, and I get it.",
            "Pulling one straight from your favorites.",
            "You told me you love this one, so I'm not gonna overthink it.",
            "One of yours, a real favorite.",
        ],
        DjSet::Throwback => &[
            "Throwback time. You haven't played this in ages, and honestly? It still holds up.",
            "Remember this one? It's been a minute.",
            "Let's dig into the archives for a second.",
            "Okay, going way back in your history for this one.",
        ],
        DjSet::Discover => &[
            "So here's something that's been sitting in your library, and you've never actually played it.",
            "Trying something new on you. Trust me on this.",
            "First listen, for you anyway. Let's see what you think.",
            "Little bit of a wildcard here.",
        ],
    };

    let setup = setups.choose(&mut rng).copied().unwrap_or("");
    let reveal = reveals.choose(&mut rng).cloned().unwrap_or_default();
    let mut parts = vec![setup.to_string(), reveal];

    if rand::random_range(0..3) == 0
        && let Some(year) = seed.production_year
        && year > 1900
    {
        let age = Local::now().year() - year;
        if age >= 15 && rand::random_bool(0.5) {
            parts.push(format!("Straight out of {}, by the way.", decade(year)));
        } else {
            parts.push(format!("That's from {year}."));
        }
    }

    let closers = [
        None,
        None,
        Some("Then I've got a few more in the same lane."),
        Some("Stick around, I've lined up some more like it."),
        Some("And a couple more after this that I think you'll like."),
        Some("Enjoy."),
    ];
    if let Some(Some(c)) = closers.choose(&mut rng) {
        parts.push((*c).to_string());
    }
    parts.join(" ")
}

fn dj_greeting() -> String {
    let mut rng = rand::rng();
    let now = Local::now();
    let day = now.format("%A").to_string();
    match now.hour() {
        5..=11 => [
            format!("Good morning!{BEAT}It's your Huefin DJ. Let's ease into this {day}."),
            "Morning! Huefin DJ here. Got some good stuff for you today.".into(),
        ]
        .choose(&mut rng)
        .cloned()
        .unwrap_or_default(),
        12..=16 => [
            "Hey, good afternoon! Huefin DJ here.".into(),
            format!("Hey there. Happy {day}.{BEAT}It's your Huefin DJ."),
        ]
        .choose(&mut rng)
        .cloned()
        .unwrap_or_default(),
        17..=21 => [
            if now.weekday() == Weekday::Fri {
                format!("It's Friday night!{BEAT}Huefin DJ here, let's get into it.")
            } else {
                format!("Good evening. It's your Huefin DJ,{BEAT}let's get into it.")
            },
            format!("Hey, hey. Huefin DJ, keeping you company this {day} night."),
        ]
        .choose(&mut rng)
        .cloned()
        .unwrap_or_default(),
        _ => [
            format!("Hey, night owl.{BEAT}Huefin DJ here. Let's keep it going."),
            "Still up? Me too. It's your Huefin DJ.".into(),
        ]
        .choose(&mut rng)
        .cloned()
        .unwrap_or_default(),
    }
}
