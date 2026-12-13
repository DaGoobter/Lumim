use std::collections::BTreeMap;

use chrono::{Datelike, Local, NaiveDate};
use serde::{Deserialize, Serialize};

use crate::error::HuefinResult;
use crate::jellyfin::client::JellyfinClient;
use crate::jellyfin::models::{BaseItem, parse_jellyfin_date};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NamedCount {
    pub name: String,
    pub count: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TopMovieEntry {
    pub item: BaseItem,
    pub label: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BiggestDay {
    pub date: String,
    pub count: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RewindSummary {
    pub year: i32,
    pub hours: f64,
    pub movies: i32,
    pub episodes: i32,
    pub titles: i32,
    pub persona: String,
    pub shows: Vec<NamedCount>,
    pub show_ids: BTreeMap<String, String>,
    pub genres: Vec<NamedCount>,
    pub months: Vec<i32>,
    pub busiest_month: Option<usize>,
    pub top_movies: Vec<TopMovieEntry>,
    pub biggest_day: Option<BiggestDay>,
    pub first_of_year: Option<BaseItem>,
}

impl RewindSummary {
    pub fn build(year: i32, items: &[BaseItem]) -> Self {
        let mut hours = 0.0_f64;
        let mut movies = 0_i32;
        let mut episodes = 0_i32;
        let mut shows: BTreeMap<String, i32> = BTreeMap::new();
        let mut show_ids: BTreeMap<String, String> = BTreeMap::new();
        let mut genres: BTreeMap<String, i32> = BTreeMap::new();
        let mut days: BTreeMap<NaiveDate, i32> = BTreeMap::new();
        let mut months = vec![0_i32; 12];
        let mut dated: Vec<(BaseItem, chrono::DateTime<chrono::Utc>)> = Vec::new();

        for item in items {
            let Some(date_str) = item
                .user_data
                .as_ref()
                .and_then(|u| u.last_played_date.as_deref())
            else {
                continue;
            };
            let Some(at) = parse_jellyfin_date(date_str) else {
                continue;
            };
            let local_dt = at.with_timezone(&Local);
            let day = local_dt.date_naive();
            if day.year() != year {
                continue;
            }
            dated.push((item.clone(), at));
            let plays = item
                .user_data
                .as_ref()
                .and_then(|u| u.play_count)
                .unwrap_or(1)
                .max(1) as f64;
            if let Some(ticks) = item.run_time_ticks {
                hours += (ticks as f64 / 36_000_000_000.0) * plays;
            }
            if item.item_type.as_deref() == Some("Episode") {
                episodes += 1;
                if let Some(sn) = item.series_name.as_deref() {
                    *shows.entry(sn.to_string()).or_insert(0) += 1;
                    if let Some(sid) = item.series_id.as_deref() {
                        show_ids.insert(sn.to_string(), sid.to_string());
                    }
                }
            } else {
                movies += 1;
            }
            if let Some(gs) = item.genres.as_ref() {
                for g in gs {
                    *genres.entry(g.clone()).or_insert(0) += 1;
                }
            }
            let m_idx = (day.month0() as usize).min(11);
            months[m_idx] += 1;
            *days.entry(day).or_insert(0) += 1;
        }

        let mut show_list: Vec<NamedCount> = shows
            .into_iter()
            .map(|(name, count)| NamedCount { name, count })
            .collect();
        show_list.sort_by(|a, b| b.count.cmp(&a.count).then_with(|| a.name.cmp(&b.name)));

        let mut genre_list: Vec<NamedCount> = genres
            .into_iter()
            .map(|(name, count)| NamedCount { name, count })
            .collect();
        genre_list.sort_by(|a, b| b.count.cmp(&a.count).then_with(|| a.name.cmp(&b.name)));

        let mut movie_dated: Vec<&(BaseItem, chrono::DateTime<chrono::Utc>)> = dated
            .iter()
            .filter(|(it, _)| it.item_type.as_deref() == Some("Movie"))
            .collect();
        movie_dated.sort_by(|a, b| {
            let pc_a =
                a.0.user_data
                    .as_ref()
                    .and_then(|u| u.play_count)
                    .unwrap_or(1);
            let pc_b =
                b.0.user_data
                    .as_ref()
                    .and_then(|u| u.play_count)
                    .unwrap_or(1);
            pc_b.cmp(&pc_a).then_with(|| b.1.cmp(&a.1))
        });

        let top_movies = movie_dated
            .into_iter()
            .take(5)
            .map(|(item, at)| {
                let n = item
                    .user_data
                    .as_ref()
                    .and_then(|u| u.play_count)
                    .unwrap_or(1);
                let label = if n > 1 {
                    format!("Watched {n} times")
                } else {
                    let ld = at.with_timezone(&Local);
                    format!("{} {}", ld.format("%b"), ld.day())
                };
                TopMovieEntry {
                    item: item.clone(),
                    label,
                }
            })
            .collect();

        let biggest_day = days
            .into_iter()
            .max_by_key(|(_, c)| *c)
            .filter(|(_, c)| *c > 1)
            .map(|(d, count)| BiggestDay {
                date: d.format("%b %-d, %Y").to_string(),
                count,
            });

        let first_of_year = dated
            .iter()
            .min_by_key(|(_, at)| *at)
            .map(|(item, _)| item.clone());

        let busiest_month = months
            .iter()
            .enumerate()
            .max_by_key(|(_, c)| *c)
            .and_then(|(idx, c)| if *c > 0 { Some(idx) } else { None });

        let titles = movies + episodes;
        let persona = compute_persona(titles, movies, episodes, &genre_list);

        Self {
            year,
            hours,
            movies,
            episodes,
            titles,
            persona,
            shows: show_list,
            show_ids,
            genres: genre_list,
            months,
            busiest_month,
            top_movies,
            biggest_day,
            first_of_year,
        }
    }
}

fn compute_persona(titles: i32, movies: i32, episodes: i32, genres: &[NamedCount]) -> String {
    if titles == 0 {
        return "A fresh start".into();
    }
    if episodes > movies * 4 {
        return "The Binger".into();
    }
    if movies > episodes {
        return "The Cinephile".into();
    }
    let g = genres
        .first()
        .map(|x| x.name.to_ascii_lowercase())
        .unwrap_or_default();
    if g.contains("horror") || g.contains("thriller") {
        "The Night Owl".into()
    } else if g.contains("comedy") {
        "The Laugh Chaser".into()
    } else if g.contains("animation") || g.contains("family") {
        "The Kid at Heart".into()
    } else if g.contains("documentary") {
        "The Curious One".into()
    } else {
        "The All-Rounder".into()
    }
}

pub async fn fetch_rewind(client: &JellyfinClient, year: i32) -> HuefinResult<RewindSummary> {
    let mut all = Vec::new();
    let mut start = 0_i32;
    while start < 20_000 {
        let mut params = BTreeMap::new();
        params.insert("recursive".into(), "true".into());
        params.insert("includeItemTypes".into(), "Movie,Episode".into());
        params.insert("filters".into(), "IsPlayed".into());
        params.insert("sortBy".into(), "DatePlayed".into());
        params.insert("sortOrder".into(), "Descending".into());
        params.insert("fields".into(), "Genres".into());
        params.insert("startIndex".into(), start.to_string());
        params.insert("limit".into(), "500".into());
        let Ok(page) = client.browse(params).await else {
            break;
        };
        let count = page.items.len();
        let last_year = page
            .items
            .last()
            .and_then(|it| it.user_data.as_ref()?.last_played_date.as_deref())
            .and_then(parse_jellyfin_date)
            .map(|d| d.with_timezone(&Local).year());
        all.extend(page.items);
        if count < 500 {
            break;
        }
        if let Some(ly) = last_year
            && ly < year
        {
            break;
        }
        start += 500;
    }
    Ok(RewindSummary::build(year, &all))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::jellyfin::models::UserItemData;

    #[test]
    fn builds_rewind_summary_and_persona() {
        let m1 = BaseItem {
            id: "m1".into(),
            name: Some("Dune".into()),
            item_type: Some("Movie".into()),
            run_time_ticks: Some(72_000_000_000),
            genres: Some(vec!["Sci-Fi".into()]),
            user_data: Some(UserItemData {
                last_played_date: Some("2026-03-14T18:00:00Z".into()),
                play_count: Some(2),
                ..Default::default()
            }),
            ..Default::default()
        };
        let m2 = BaseItem {
            id: "m2".into(),
            name: Some("Blade Runner".into()),
            item_type: Some("Movie".into()),
            run_time_ticks: Some(36_000_000_000),
            genres: Some(vec!["Sci-Fi".into()]),
            user_data: Some(UserItemData {
                last_played_date: Some("2026-03-14T22:00:00Z".into()),
                play_count: Some(1),
                ..Default::default()
            }),
            ..Default::default()
        };
        let summary = RewindSummary::build(2026, &[m1, m2]);
        assert_eq!(summary.movies, 2);
        assert_eq!(summary.persona, "The Cinephile");
        assert!((summary.hours - 5.0).abs() < 1e-6);
        assert_eq!(summary.top_movies.first().unwrap().label, "Watched 2 times");
        assert!(summary.biggest_day.is_some());
    }
}
