use std::io;
use std::mem::ManuallyDrop;
use std::ptr::{null, null_mut};
use std::slice;

use windows_sys::core::w;
use windows_sys::Win32::Security::Cryptography::{
    CertAddEncodedCertificateToStore, CertCloseStore, CertCreateCertificateContext,
    CertDeleteCertificateFromStore, CertFindCertificateInStore, CertFreeCertificateContext,
    CertOpenSystemStoreW, CERT_CONTEXT, CERT_FIND_EXISTING, CERT_STORE_ADD_REPLACE_EXISTING,
    HCERTSTORE, PKCS_7_ASN_ENCODING, X509_ASN_ENCODING,
};

use crate::desktop::platform::RootStep;

const ENCODING: u32 = X509_ASN_ENCODING | PKCS_7_ASN_ENCODING;

pub(in crate::desktop) fn take(step: RootStep, certificate: &[u8]) -> io::Result<bool> {
    let store = Store::open()?;
    match step {
        RootStep::Find => {}
        RootStep::Add => store.add(certificate)?,
        RootStep::Remove => store.remove(certificate)?,
    }
    Ok(store.find(certificate)?.is_some())
}

struct Store(HCERTSTORE);

struct Certificate(*const CERT_CONTEXT);

impl Store {
    fn open() -> io::Result<Self> {
        // SAFETY: the name is a NUL-terminated literal.
        let store = unsafe { CertOpenSystemStoreW(0, w!("ROOT")) };
        match store.is_null() {
            true => Err(io::Error::last_os_error()),
            false => Ok(Store(store)),
        }
    }

    /// The system finds by issuer and serial number, which another may share.
    fn find(&self, certificate: &[u8]) -> io::Result<Option<Certificate>> {
        let wanted = Certificate::of(certificate)?;
        let mut last = null();
        loop {
            // SAFETY: the store and `wanted` are open, and the call frees `last`.
            let found = unsafe {
                CertFindCertificateInStore(
                    self.0,
                    ENCODING,
                    0,
                    CERT_FIND_EXISTING,
                    wanted.0.cast(),
                    last,
                )
            };
            if found.is_null() {
                return Ok(None);
            }
            let found = ManuallyDrop::new(Certificate(found));
            if found.encoded() == certificate {
                return Ok(Some(ManuallyDrop::into_inner(found)));
            }
            last = found.0;
        }
    }

    fn add(&self, certificate: &[u8]) -> io::Result<()> {
        // SAFETY: the store is open, and the bytes outlive the call.
        let added = unsafe {
            CertAddEncodedCertificateToStore(
                self.0,
                ENCODING,
                certificate.as_ptr(),
                certificate.len() as u32,
                CERT_STORE_ADD_REPLACE_EXISTING,
                null_mut(),
            )
        };
        done(added)
    }

    fn remove(&self, certificate: &[u8]) -> io::Result<()> {
        let Some(found) = self.find(certificate)? else {
            return Ok(());
        };
        let found = ManuallyDrop::new(found);
        // SAFETY: the context is held, and the call frees it even when it fails.
        done(unsafe { CertDeleteCertificateFromStore(found.0) })
    }
}

impl Drop for Store {
    fn drop(&mut self) {
        // SAFETY: the store was opened, and is closed once.
        unsafe { CertCloseStore(self.0, 0) };
    }
}

impl Certificate {
    fn of(encoded: &[u8]) -> io::Result<Self> {
        // SAFETY: the bytes outlive the call, which copies them.
        let context = unsafe {
            CertCreateCertificateContext(ENCODING, encoded.as_ptr(), encoded.len() as u32)
        };
        match context.is_null() {
            true => Err(io::Error::last_os_error()),
            false => Ok(Certificate(context)),
        }
    }

    fn encoded(&self) -> &[u8] {
        // SAFETY: the context is held, and gives its own bytes.
        unsafe {
            let context = &*self.0;
            slice::from_raw_parts(context.pbCertEncoded, context.cbCertEncoded as usize)
        }
    }
}

impl Drop for Certificate {
    fn drop(&mut self) {
        // SAFETY: the context is held, and is freed once.
        unsafe { CertFreeCertificateContext(self.0) };
    }
}

fn done(succeeded: i32) -> io::Result<()> {
    match succeeded {
        0 => Err(io::Error::last_os_error()),
        _ => Ok(()),
    }
}
