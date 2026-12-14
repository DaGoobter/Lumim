pub mod admin;
pub mod audio;
pub mod auth;
pub mod downloads;
pub mod library;
pub mod player;
pub mod reader;
pub mod seerr;
pub mod settings;
pub mod syncplay;
pub mod system;

use std::fmt::Display;

pub fn err<E: Display>(e: E) -> String {
    e.to_string()
}
