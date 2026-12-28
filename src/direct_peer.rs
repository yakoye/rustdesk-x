use hbb_common::{
    config::{self, Config, LocalConfig},
    sodiumoxide::base64,
    toml::Value,
    ResultType,
};
use serde::Deserialize;
use std::{
    fs,
    net::{Ipv4Addr, Ipv6Addr, SocketAddr},
    path::{Path, PathBuf},
    sync::Mutex,
};

pub const USERNAME_OPTION: &str = "direct-peer-username";

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Edit {
    old_address: String,
    address: String,
    username: String,
    replace: bool,
}

static EDIT_LOCK: Mutex<()> = Mutex::new(());

fn is_direct_address(address: &str) -> bool {
    address.len() <= 253
        && (address.parse::<Ipv4Addr>().is_ok()
            || (address.parse::<Ipv6Addr>().is_ok() && hbb_common::is_ipv6_str(address))
            || address
                .parse::<SocketAddr>()
                .is_ok_and(|socket| socket.port() != 0 && hbb_common::is_ip_str(address))
            || (hbb_common::is_domain_port_str(address)
                && address
                    .rsplit_once(':')
                    .and_then(|(_, port)| port.parse::<u16>().ok())
                    .is_some_and(|port| port != 0)))
}

fn peer_path(directory: &Path, address: &str) -> PathBuf {
    // Match PeerConfig's on-disk key for validated direct addresses.
    let name = if address.contains(':') {
        format!(
            "base64_{}",
            base64::encode(address, base64::Variant::Original)
        )
    } else {
        address.to_owned()
    };
    directory.join(format!("{name}.toml"))
}

fn read_peer(path: &Path) -> ResultType<Value> {
    if !fs::symlink_metadata(path)?.is_file() {
        hbb_common::bail!("Peer config is not a regular file");
    }
    Ok(hbb_common::toml::from_str(&fs::read_to_string(path)?)?)
}

fn update_peer(
    directory: &Path,
    old_address: &str,
    address: &str,
    username: &str,
    replace: bool,
) -> ResultType<&'static str> {
    let old_path = peer_path(directory, old_address);
    let new_path = peer_path(directory, address);
    let same = old_address.eq_ignore_ascii_case(address) && cfg!(windows) || old_address == address;
    let mut stored = match read_peer(&old_path) {
        Ok(stored) => stored,
        Err(error)
            if error
                .downcast_ref::<std::io::Error>()
                .is_some_and(|error| error.kind() == std::io::ErrorKind::NotFound) =>
        {
            return Ok("missing")
        }
        Err(error) => return Err(error),
    };
    let root = stored
        .as_table_mut()
        .ok_or_else(|| hbb_common::anyhow::anyhow!("Invalid peer config"))?;
    if !same {
        // A trusted-device credential belongs to the original connection identity.
        root.remove("trusted_device_v2");
    }
    let options = root
        .entry("options")
        .or_insert_with(|| Value::Table(Default::default()))
        .as_table_mut()
        .ok_or_else(|| hbb_common::anyhow::anyhow!("Invalid peer options"))?;
    if username.is_empty() {
        options.remove(USERNAME_OPTION);
    } else {
        options.insert(
            USERNAME_OPTION.to_owned(),
            Value::String(username.to_owned()),
        );
    }
    if same {
        config::store_path(old_path, stored)?;
        return Ok("ok");
    }

    let previous = match read_peer(&new_path) {
        Ok(_) if !replace => return Ok("exists"),
        Ok(previous) => Some(previous),
        Err(error)
            if error
                .downcast_ref::<std::io::Error>()
                .is_some_and(|error| error.kind() == std::io::ErrorKind::NotFound) =>
        {
            None
        }
        Err(error) => return Err(error),
    };
    if previous.is_some() {
        config::store_path(new_path.clone(), stored)?;
    } else {
        let staged = directory.join(format!(".edit-{}", hbb_common::uuid::Uuid::new_v4()));
        config::store_path(staged.clone(), stored)?;
        let published = fs::hard_link(&staged, &new_path);
        if let Err(error) = fs::remove_file(staged) {
            hbb_common::log::warn!("Failed to remove staged direct peer settings: {error}");
        }
        match published {
            Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => return Ok("exists"),
            result => result?,
        }
    }
    if let Err(error) = fs::remove_file(old_path) {
        if let Some(previous) = previous {
            config::store_path(new_path, previous)?;
        } else {
            fs::remove_file(new_path)?;
        }
        return Err(error.into());
    }
    Ok("ok")
}

pub fn edit(request: &str) -> &'static str {
    let Ok(edit) = serde_json::from_str::<Edit>(request) else {
        return "invalid";
    };
    let old = edit.old_address.as_str();
    let address = edit.address.trim();
    let username = edit.username.trim();
    if !is_direct_address(old) || !is_direct_address(address) {
        return "address";
    }
    if username.chars().count() > 128 || username.chars().any(char::is_control) {
        return "username";
    }
    let Ok(_lock) = EDIT_LOCK.lock() else {
        return "failed";
    };
    if crate::flutter::sessions::get_sessions()
        .iter()
        .any(|session| {
            let config = session.lc.read().unwrap();
            let id = config.get_id();
            id.eq_ignore_ascii_case(old) || id.eq_ignore_ascii_case(address)
        })
    {
        return "active";
    }
    match update_peer(&Config::path("peers"), old, address, username, edit.replace) {
        Ok("ok") => {
            if old != address && (!cfg!(windows) || !old.eq_ignore_ascii_case(address)) {
                let mut favs = LocalConfig::get_fav();
                if favs.iter().any(|id| id == old) {
                    if favs.iter().any(|id| id == address) {
                        favs.retain(|id| id != old);
                    } else {
                        for id in favs.iter_mut().filter(|id| id.as_str() == old) {
                            *id = address.to_owned();
                        }
                    }
                    LocalConfig::set_fav(favs);
                }
                if LocalConfig::get_remote_id() == old {
                    LocalConfig::set_remote_id(address);
                }
            }
            "ok"
        }
        Ok(status) => status,
        Err(error) => {
            // Parsing errors may contain configuration values.
            if let Some(io) = error.downcast_ref::<std::io::Error>() {
                hbb_common::log::warn!("Failed to edit direct peer settings: {:?}", io.kind());
            } else {
                hbb_common::log::warn!("Failed to edit direct peer settings");
            }
            "failed"
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn direct_addresses_follow_connection_syntax() {
        for valid in ["192.0.2.20", "192.0.2.20:21118", "[2001:db8::2]:21118", "mac.example.com:21118"] {
            assert!(is_direct_address(valid), "{valid}");
        }
        for invalid in ["123456789", "../192.0.2.20", "192.0.2.20:0", "192.0.2.20:65536", "root@192.0.2.20", "https://192.0.2.20"] {
            assert!(!is_direct_address(invalid), "{invalid}");
        }
    }

    #[test]
    fn edit_keeps_saved_settings_and_requires_confirmation_for_existing_address() {
        let dir = std::env::temp_dir().join(hbb_common::uuid::Uuid::new_v4().to_string());
        fs::create_dir(&dir).unwrap();
        let old = "192.0.2.20";
        let new = "192.0.2.21:21118";
        let old_path = peer_path(&dir, old);
        let new_path = peer_path(&dir, new);
        let settings = r#"
password = [1, 2, 3]
trusted_device_v2 = "old-token"
view_style = "adaptive"
[options]
alias = "example-wire"
custom-keyboard-mapping-v1 = "keyboard-settings"
[ui_flutter]
window = "remembered"
[info]
username = "root"
hostname = "example-host"
platform = "Mac OS"
"#;
        fs::write(&old_path, settings).unwrap();
        fs::write(&new_path, "[options]\nalias = 'existing'\n").unwrap();
        assert_eq!(update_peer(&dir, old, new, "sample-user", false).unwrap(), "exists");
        assert_eq!(fs::read_to_string(&old_path).unwrap(), settings);
        assert_eq!(read_peer(&new_path).unwrap()["options"]["alias"].as_str(), Some("existing"));
        assert_eq!(update_peer(&dir, old, new, "sample-user", true).unwrap(), "ok");
        let mut expected: Value = hbb_common::toml::from_str(settings).unwrap();
        expected.as_table_mut().unwrap().remove("trusted_device_v2");
        expected["options"].as_table_mut().unwrap().insert(USERNAME_OPTION.into(), Value::String("sample-user".into()));
        assert_eq!(read_peer(&new_path).unwrap(), expected);
        assert!(!old_path.exists());
        assert_eq!(update_peer(&dir, new, new, "", false).unwrap(), "ok");
        assert!(read_peer(&new_path).unwrap()["options"].get(USERNAME_OPTION).is_none());
        assert_eq!(update_peer(&dir, new, old, "second-user", false).unwrap(), "ok");
        assert_eq!(read_peer(&old_path).unwrap()["options"][USERNAME_OPTION].as_str(), Some("second-user"));
        assert!(!new_path.exists());
        fs::remove_file(old_path).unwrap();
        fs::remove_dir(dir).unwrap();
    }
}
