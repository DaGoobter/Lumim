use thiserror::Error;

#[derive(Debug, Error)]
pub enum HuefinError {
    #[error("Wrong username or password, or your session expired.")]
    Unauthorized,
    #[error("The server said no (403).")]
    Forbidden,
    #[error("Not found on the server.")]
    NotFound,
    #[error("Server error (HTTP {0}).")]
    HttpStatus(u16),
    #[error("Network error: {0}")]
    Network(#[from] reqwest::Error),
    #[error("URL error: {0}")]
    Url(#[from] url::ParseError),
    #[error("Storage error: {0}")]
    Storage(#[from] rusqlite::Error),
    #[error("Serialization error: {0}")]
    Json(#[from] serde_json::Error),
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
    #[error("Media engine error: {0}")]
    Engine(String),
    #[error("{0}")]
    Message(String),
}

impl HuefinError {
    pub fn from_status(code: u16) -> Self {
        match code {
            401 => Self::Unauthorized,
            403 => Self::Forbidden,
            404 => Self::NotFound,
            other => Self::HttpStatus(other),
        }
    }
}

pub type HuefinResult<T> = Result<T, HuefinError>;
