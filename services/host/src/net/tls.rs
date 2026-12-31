use std::fmt;
use std::sync::Arc;

use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::crypto::{ring, CryptoProvider};
use rustls::pki_types::pem::PemObject;
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::{ClientConfig, DigitallySignedStruct, Error, SignatureScheme};

use super::{failed, Answer, Site};

type Verifier = Arc<dyn ServerCertVerifier>;

/// Two configs, so that no session begun unchecked is resumed as a checked one.
pub(super) struct Tls {
    checked: Result<Arc<ClientConfig>, Error>,
    unchecked: Result<Arc<ClientConfig>, Error>,
}

impl Tls {
    pub fn new(roots: &[u8], site: &Arc<dyn Site>) -> Self {
        #[expect(
            deprecated,
            reason = "it has no post-quantum keys; aws-lc-rs is larger"
        )]
        let provider = Arc::new(ring::default_provider());
        let roots = CertificateDer::pem_slice_iter(roots).flatten().collect();
        let system = system(roots, &provider, &**site);
        let config = |verifier: Verifier| {
            let config = ClientConfig::builder_with_provider(provider.clone())
                .with_safe_default_protocol_versions()?
                .dangerous()
                .with_custom_certificate_verifier(verifier)
                .with_no_client_auth();
            Ok(Arc::new(config))
        };
        let schemes = provider.signature_verification_algorithms;
        let unchecked = Unchecked {
            system: system.clone(),
            schemes: schemes.supported_schemes(),
            site: site.clone(),
        };
        Tls {
            checked: system.and_then(config),
            unchecked: config(Arc::new(unchecked)),
        }
    }

    pub fn config(&self, checks_certificates: bool) -> Answer<Arc<ClientConfig>> {
        let config = match checks_certificates {
            true => &self.checked,
            false => &self.unchecked,
        };
        config.clone().map_err(|error| failed("request_tls", error))
    }
}

/// A server that has only what rustls leaves out, such as CBC or a key exchange
/// by RSA, says no more than that the handshake failed.
pub(super) fn reason(error: &Error) -> &'static str {
    use rustls::AlertDescription::{HandshakeFailure, InsufficientSecurity, ProtocolVersion};

    match error {
        Error::PeerIncompatible(_)
        | Error::AlertReceived(HandshakeFailure | InsufficientSecurity | ProtocolVersion) => {
            "request_tls_unsupported"
        }
        _ => "request_tls",
    }
}

/// The system decides, so what the user or an administrator installed counts.
#[cfg(any(windows, target_vendor = "apple"))]
fn system(
    roots: Vec<CertificateDer<'static>>,
    provider: &Arc<CryptoProvider>,
    site: &dyn Site,
) -> Result<Verifier, Error> {
    use rustls_platform_verifier::Verifier;

    if !roots.is_empty() {
        match Verifier::new_with_extra_roots(roots, provider.clone()) {
            Ok(verifier) => return Ok(Arc::new(verifier)),
            Err(error) => site.log(&format!("the bundled certificates: {error}")),
        }
    }
    Ok(Arc::new(Verifier::new(provider.clone())?))
}

#[cfg(not(any(windows, target_vendor = "apple")))]
fn system(
    roots: Vec<CertificateDer<'static>>,
    provider: &Arc<CryptoProvider>,
    site: &dyn Site,
) -> Result<Verifier, Error> {
    use rustls::client::WebPkiServerVerifier;
    use rustls::RootCertStore;

    let mut trusted = RootCertStore::empty();
    trusted.add_parsable_certificates(concord_platform::system_root_certs());
    trusted.add_parsable_certificates(roots);
    let count = trusted.len();
    let verifier = WebPkiServerVerifier::builder_with_provider(trusted.into(), provider.clone());
    let verifier = verifier.build().map_err(|error| {
        site.log(&format!("{count} trusted certificates: {error}"));
        Error::General(error.to_string())
    })?;
    Ok(verifier)
}

/// For a user who turned the check off: says what the system finds and goes on.
struct Unchecked {
    system: Result<Verifier, Error>,
    schemes: Vec<SignatureScheme>,
    site: Arc<dyn Site>,
}

impl fmt::Debug for Unchecked {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("Unchecked")
    }
}

/// A signature by a certificate that anyone may have made proves nothing, and
/// checking it would refuse the old ones that some devices have.
impl ServerCertVerifier for Unchecked {
    fn verify_server_cert(
        &self,
        certificate: &CertificateDer<'_>,
        intermediates: &[CertificateDer<'_>],
        name: &ServerName<'_>,
        ocsp: &[u8],
        now: UnixTime,
    ) -> Result<ServerCertVerified, Error> {
        let checked = self.system.clone().and_then(|system| {
            system.verify_server_cert(certificate, intermediates, name, ocsp, now)
        });
        if let Err(error) = checked {
            let name = name.to_str();
            let line = format!("untrusted certificate for {name}, let through: {error}");
            self.site.log(&line);
        }
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        _: &[u8],
        _: &CertificateDer<'_>,
        _: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, Error> {
        Ok(HandshakeSignatureValid::assertion())
    }

    fn verify_tls13_signature(
        &self,
        _: &[u8],
        _: &CertificateDer<'_>,
        _: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, Error> {
        Ok(HandshakeSignatureValid::assertion())
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.schemes.clone()
    }
}
