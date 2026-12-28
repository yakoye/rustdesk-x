use super::LoginConfigHandler;

#[derive(Default, PartialEq, Eq)]
pub(super) enum LoginMethod {
    #[default]
    Automatic,
    RequestApproval,
}

impl LoginConfigHandler {
    pub(crate) fn set_login_method(&mut self, method: &str) -> bool {
        self.login_method = match method {
            "request-approval" => LoginMethod::RequestApproval,
            _ => return false,
        };
        true
    }

    pub(super) fn reject_password(&mut self) {
        // A late error after login must not invalidate an established session.
        // Session::reconnect resets peer_info before sending another login.
        if self.peer_info.is_some() {
            return;
        }
        let rejected = std::mem::take(&mut self.password);
        if self.password_source != super::PasswordSource::PeerConfig {
            return;
        }
        self.password_source = super::PasswordSource::Undefined;
        if self.skips_saved_password() || rejected.is_empty() || self.id.is_empty() {
            return;
        }

        // A second session may already have replaced this device's saved password.
        let mut current = self.load_config();
        if current.password == rejected {
            current.password.clear();
            current.store(&self.id);
        }
        self.config.password = current.password;
        // Keep the existing remember choice for the retry. Only success persists it.
    }

    pub(crate) fn skips_saved_password(&self) -> bool {
        self.login_method != LoginMethod::Automatic
    }

    pub(crate) fn get_login_method(&self) -> &'static str {
        match self.login_method {
            LoginMethod::Automatic => "",
            LoginMethod::RequestApproval => "request-approval",
        }
    }
}

#[cfg(all(test, feature = "flutter"))]
mod tests {
    use crate::{client, flutter::FlutterHandler, ui_session_interface::Session};
    use base::message_proto::{Hash, Message, PeerInfo};
    use hbb_common::{
        config::PeerConfig, protobuf::Message as _, rendezvous_proto::ConnType, tcp::FramedStream,
        tokio, Stream,
    };

    async fn connection() -> (Stream, Stream) {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let client = tokio::net::TcpStream::connect(addr).await.unwrap();
        let (socket, addr) = listener.accept().await.unwrap();
        (
            Stream::Tcp(FramedStream::from(client, listener.local_addr().unwrap())),
            Stream::Tcp(FramedStream::from(socket, addr)),
        )
    }

    async fn received_password(peer: &mut Stream) -> Vec<u8> {
        let bytes = peer.next_timeout(3000).await.unwrap().unwrap();
        Message::parse_from_bytes(&bytes)
            .unwrap()
            .login_request()
            .password
            .to_vec()
    }

    #[test]
    fn session_creation_initializes_login_method() {
        let remote_id = hbb_common::config::LocalConfig::get_remote_id();
        for method in ["", "request-approval"] {
            let session_id = uuid::Uuid::new_v4();
            let result = crate::flutter_ffi::session_add_sync(
                session_id,
                format!("login-method-init-{}", session_id),
                false,
                false,
                false,
                false,
                false,
                String::new(),
                false,
                String::new(),
                false,
                None,
                method.to_owned(),
            );
            let monitor_session_id = uuid::Uuid::new_v4();
            let monitor_result = crate::flutter_ffi::session_add_existed_sync(
                format!("login-method-init-{}", session_id),
                monitor_session_id,
                vec![0],
                false,
            );
            let methods = [session_id, monitor_session_id].map(|id| {
                crate::flutter_ffi::session_get_common_sync(
                    id,
                    "login_method".to_owned(),
                    String::new(),
                )
                .0
            });
            crate::flutter::sessions::remove_session_by_session_id(&monitor_session_id);
            let session = crate::flutter::sessions::remove_session_by_session_id(&session_id);
            hbb_common::config::LocalConfig::set_remote_id(&remote_id);
            assert!(result.0.is_empty(), "{}", result.0);
            assert!(monitor_result.0.is_empty(), "{}", monitor_result.0);
            assert_eq!(methods, [Some(method.to_owned()), Some(method.to_owned())]);
            let session = session.unwrap();
            let request = session
                .lc
                .read()
                .unwrap()
                .create_login_msg(String::new(), String::new(), vec![1; 32]);
            assert_eq!(
                request.login_request().password.is_empty(),
                method == "request-approval"
            );
        }
    }

    #[tokio::test]
    async fn configured_passwords_are_skipped_only_for_the_selected_connection() {
        for conn_type in [
            ConnType::DEFAULT_CONN,
            ConnType::FILE_TRANSFER,
            ConnType::VIEW_CAMERA,
            ConnType::PORT_FORWARD,
            ConnType::RDP,
            ConnType::TERMINAL,
        ] {
            for skip in [false, true] {
                let session = Session::<FlutterHandler>::default();
                {
                    let mut lc = session.lc.write().unwrap();
                    lc.id = format!("skip-saved-password-test-{}", uuid::Uuid::new_v4());
                    lc.conn_type = conn_type;
                    lc.config.password = vec![1; 32];
                    lc.password = vec![2; 32];
                    lc.shared_password = Some("shared password".into());
                    let token = lc.get_conn_token();
                    if skip {
                        assert!(lc.set_login_method("request-approval"));
                    }
                    assert_eq!(lc.get_conn_token(), token);
                    let request = lc.create_login_msg(String::new(), String::new(), vec![4; 32]);
                    assert_eq!(request.login_request().password.is_empty(), skip);
                }
                let (mut stream, mut peer) = connection().await;
                assert!(
                    client::handle_hash(
                        session.lc.clone(),
                        "preset password",
                        Hash {
                            salt: "salt".into(),
                            challenge: "challenge".into(),
                            ..Default::default()
                        },
                        &session,
                        &mut Default::default(),
                        &mut stream,
                    )
                    .await
                );
                let password = received_password(&mut peer).await;
                assert_eq!(password.is_empty(), skip);
            }
        }
    }

    #[tokio::test]
    async fn admin_terminal_waits_for_os_credentials_before_requesting_approval() {
        let session = Session::<FlutterHandler>::default();
        {
            let mut lc = session.lc.write().unwrap();
            lc.conn_type = ConnType::TERMINAL;
            lc.is_terminal_admin = true;
            assert!(lc.set_login_method("request-approval"));
        }
        let (mut stream, mut peer) = connection().await;
        let mut trust = Default::default();
        assert!(
            client::handle_hash(
                session.lc.clone(),
                "preset password",
                Hash::default(),
                &session,
                &mut trust,
                &mut stream,
            )
            .await
        );
        assert!(peer.next_timeout(50).await.is_none());
        client::handle_login_from_ui(
            session.lc.clone(),
            "administrator".into(),
            "os password".into(),
            String::new(),
            false,
            &mut trust,
            &mut stream,
        )
        .await
        .unwrap();
        let bytes = peer.next_timeout(3000).await.unwrap().unwrap();
        let message = Message::parse_from_bytes(&bytes).unwrap();
        let login = message.login_request();
        assert!(login.password.is_empty());
        assert_eq!(login.os_login.username, "administrator");
        assert_eq!(login.os_login.password, "os password");
    }

    #[test]
    fn request_approval_does_not_save_personal_ab_password() {
        for request_approval in [false, true] {
            let mut lc = client::LoginConfigHandler::default();
            lc.id = format!("request-approval-ab-password-test-{}", uuid::Uuid::new_v4());
            lc.password = vec![3; 32];
            lc.password_source = client::PasswordSource::PersonalAb(lc.password.clone());
            if request_approval {
                assert!(lc.set_login_method("request-approval"));
            }
            lc.handle_peer_info(&PeerInfo::default());
            let saved = PeerConfig::load(&lc.id).password;
            PeerConfig::remove(&lc.id);
            assert_eq!(
                saved,
                if request_approval {
                    Vec::new()
                } else {
                    lc.password
                }
            );
        }
    }

    #[tokio::test]
    async fn request_approval_preserves_saved_password() {
        let (mut stream, mut peer) = connection().await;
        let id = format!("skip-saved-password-test-{}", uuid::Uuid::new_v4());
        let mut config = PeerConfig::default();
        config.password = vec![3; 32];
        config.store(&id);
        let session = Session::<FlutterHandler>::default();
        {
            let mut lc = session.lc.write().unwrap();
            lc.initialize(
                id.clone(),
                ConnType::DEFAULT_CONN,
                None,
                false,
                None,
                None,
                None,
                "",
            );
            assert!(!lc.set_login_method("password"));
            assert!(lc.set_login_method("request-approval"));
        }
        assert!(
            client::handle_hash(
                session.lc.clone(),
                "",
                Hash::default(),
                &session,
                &mut Default::default(),
                &mut stream,
            )
            .await
        );
        let first = received_password(&mut peer).await;
        assert!(first.is_empty());
        session
            .lc
            .write()
            .unwrap()
            .handle_peer_info(&PeerInfo::default());
        let saved = PeerConfig::load(&id).password;
        PeerConfig::remove(&id);
        assert_eq!(saved, config.password);
    }

    #[test]
    fn timeout_empty_password_and_second_factor_do_not_forget_the_saved_password() {
        let session = Session::<FlutterHandler>::default();
        let id = format!("timeout-{}", uuid::Uuid::new_v4());
        let mut config = PeerConfig::default();
        config.password = vec![3; 32];
        config.store(&id);
        for err in [
            "Connection timed out",
            client::LOGIN_MSG_PASSWORD_EMPTY,
            client::LOGIN_MSG_2FA_WRONG,
        ] {
            {
                let mut lc = session.lc.write().unwrap();
                lc.id = id.clone();
                lc.config = config.clone();
                lc.password = config.password.clone();
                lc.password_source = client::PasswordSource::PeerConfig;
            }
            client::handle_login_error(session.lc.clone(), err, &session);
            assert_eq!(PeerConfig::load(&id).password, config.password);
            assert_eq!(session.lc.read().unwrap().config.password, config.password);
        }
        PeerConfig::remove(&id);
    }

    #[test]
    fn rejected_manual_approval_and_stale_attempts_preserve_current_credentials() {
        let mut lc = client::LoginConfigHandler::default();
        lc.id = format!("stale-{}", uuid::Uuid::new_v4());
        lc.config.password = vec![4; 32];
        lc.config.store(&lc.id);
        for source in [
            client::PasswordSource::Undefined,
            client::PasswordSource::SharedAb("example".into()),
            client::PasswordSource::PersonalAb(vec![4; 32]),
        ] {
            lc.password_source = source;
            lc.password = lc.config.password.clone();
            lc.reject_password();
            assert_eq!(PeerConfig::load(&lc.id).password, vec![4; 32]);
        }
        let mut newer = lc.config.clone();
        newer.password = vec![5; 32];
        newer.store(&lc.id);
        lc.password_source = client::PasswordSource::PeerConfig;
        lc.password = lc.config.password.clone();
        lc.reject_password();
        assert_eq!(lc.config.password, newer.password);
        assert!(lc.set_login_method("request-approval"));
        lc.password_source = client::PasswordSource::PeerConfig;
        lc.password = newer.password.clone();
        lc.reject_password();
        assert_eq!(PeerConfig::load(&lc.id).password, newer.password);
        PeerConfig::remove(&lc.id);
    }

    #[tokio::test]
    async fn direct_retry_replaces_only_the_rejected_address_after_success() {
        let wifi = format!("wifi-{}", uuid::Uuid::new_v4());
        let wired = format!("wired-{}", uuid::Uuid::new_v4());
        let mut config = PeerConfig::default();
        config.password = vec![1; 32];
        config.options.insert("alias".into(), "example-wifi".into());
        config.store(&wifi);
        config.password = vec![2; 32];
        config.store(&wired);
        let session = Session::<FlutterHandler>::default();
        session.lc.write().unwrap().initialize(
            wifi.clone(),
            ConnType::DEFAULT_CONN,
            None,
            false,
            None,
            None,
            None,
            "",
        );
        let (mut stream, mut peer) = connection().await;
        let mut trust = Default::default();
        let challenge = || Hash {
            salt: "local-test".into(),
            challenge: "test-only".into(),
            ..Default::default()
        };
        assert!(
            client::handle_hash(
                session.lc.clone(),
                "",
                challenge(),
                &session,
                &mut trust,
                &mut stream
            )
            .await
        );
        let rejected = received_password(&mut peer).await;
        assert!(!rejected.is_empty());
        assert!(client::handle_login_error(
            session.lc.clone(),
            client::LOGIN_MSG_PASSWORD_WRONG,
            &session
        ));
        assert!(PeerConfig::load(&wifi).password.is_empty());
        assert_eq!(PeerConfig::load(&wired).password, vec![2; 32]);
        {
            let lc = session.lc.read().unwrap();
            assert!(lc.password.is_empty() && lc.config.password.is_empty());
            assert!(lc.remember);
        }
        client::handle_login_from_ui(
            session.lc.clone(),
            String::new(),
            String::new(),
            r"  example\\test\x  ".into(),
            true,
            &mut trust,
            &mut stream,
        )
        .await
        .unwrap();
        let accepted = received_password(&mut peer).await;
        assert_ne!(rejected, accepted);
        assert!(PeerConfig::load(&wifi).password.is_empty());
        session
            .lc
            .write()
            .unwrap()
            .handle_peer_info(&PeerInfo::default());
        let saved = PeerConfig::load(&wifi);
        assert_eq!(saved.options["alias"], "example-wifi");
        assert!(!saved.password.is_empty());
        assert_ne!(saved.password, vec![1; 32]);
        assert_eq!(PeerConfig::load(&wired).password, vec![2; 32]);
        let next = Session::<FlutterHandler>::default();
        next.lc.write().unwrap().initialize(
            wifi.clone(),
            ConnType::DEFAULT_CONN,
            None,
            false,
            None,
            None,
            None,
            "",
        );
        assert!(
            client::handle_hash(
                next.lc.clone(),
                "",
                challenge(),
                &next,
                &mut Default::default(),
                &mut stream
            )
            .await
        );
        let replayed = received_password(&mut peer).await;
        assert_eq!(accepted, replayed);

        // A drop and reconnect can reuse either a newly remembered password
        // or one that was loaded when the session started.
        for current in [&session, &next] {
            saved.store(&wifi);
            {
                let mut lc = current.lc.write().unwrap();
                lc.peer_info = Some(PeerInfo::default());
                lc.handle_peer_info(&PeerInfo::default());
                lc.reject_password();
                assert_eq!(PeerConfig::load(&wifi).password, saved.password);
                lc.peer_info = None;
            }
            assert!(
                client::handle_hash(
                    current.lc.clone(),
                    "",
                    challenge(),
                    current,
                    &mut Default::default(),
                    &mut stream
                )
                .await
            );
            assert_eq!(received_password(&mut peer).await, accepted);
            current.lc.write().unwrap().reject_password();
            assert!(PeerConfig::load(&wifi).password.is_empty());
            assert_eq!(PeerConfig::load(&wired).password, vec![2; 32]);
        }
        PeerConfig::remove(&wifi);
        PeerConfig::remove(&wired);
    }
}
