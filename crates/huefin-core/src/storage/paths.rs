use std::path::PathBuf;

#[derive(Debug, Clone)]
pub struct AppPaths {
    pub root_dir: PathBuf,
    pub db_path: PathBuf,
    pub image_cache_dir: PathBuf,
    pub book_cache_dir: PathBuf,
    pub downloads_dir: PathBuf,
    pub shader_cache_dir: PathBuf,
}

impl AppPaths {
    pub fn resolve() -> Self {
        let base = if cfg!(windows) {
            dirs::data_local_dir()
                .unwrap_or_else(|| PathBuf::from("."))
                .join("Huefin")
        } else {
            dirs::data_local_dir()
                .unwrap_or_else(|| PathBuf::from(".huefin"))
                .join("huefin")
        };
        Self::from_root(base)
    }

    pub fn from_root(root_dir: PathBuf) -> Self {
        Self {
            db_path: root_dir.join("state.db"),
            image_cache_dir: root_dir.join("cache").join("images"),
            book_cache_dir: root_dir.join("cache").join("books"),
            downloads_dir: root_dir.join("downloads"),
            shader_cache_dir: root_dir.join("cache").join("shaders"),
            root_dir,
        }
    }

    pub fn ensure_dirs(&self) -> std::io::Result<()> {
        std::fs::create_dir_all(&self.root_dir)?;
        std::fs::create_dir_all(&self.image_cache_dir)?;
        std::fs::create_dir_all(&self.book_cache_dir)?;
        std::fs::create_dir_all(&self.downloads_dir)?;
        std::fs::create_dir_all(&self.shader_cache_dir)?;
        Ok(())
    }

    /// Legacy Kotlin desktop data directory (%USERPROFILE%/.huefin) for one-time migration.
    pub fn legacy_home_dir() -> Option<PathBuf> {
        dirs::home_dir().map(|h| h.join(".huefin"))
    }
}
