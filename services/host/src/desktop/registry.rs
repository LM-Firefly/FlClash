use std::ffi::c_void;
use std::io::{self, ErrorKind};
use std::ptr::{null, null_mut};

use windows_sys::Win32::Foundation::{
    ERROR_FILE_NOT_FOUND, ERROR_MORE_DATA, ERROR_SUCCESS, WIN32_ERROR,
};
use windows_sys::Win32::System::Registry::{
    RegCloseKey, RegCreateKeyExW, RegDeleteValueW, RegGetValueW, RegOpenKeyExW, RegSetValueExW,
    HKEY, KEY_READ, KEY_WRITE, REG_OPTION_NON_VOLATILE, REG_ROUTINE_FLAGS, REG_SZ, REG_VALUE_TYPE,
    RRF_NOEXPAND, RRF_RT_REG_BINARY, RRF_RT_REG_DWORD, RRF_RT_REG_EXPAND_SZ, RRF_RT_REG_SZ,
};

pub(super) fn wide(value: &str) -> Vec<u16> {
    value.encode_utf16().chain(std::iter::once(0)).collect()
}

pub struct Key(pub(super) HKEY);

impl Key {
    pub fn open(root: HKEY, path: &str) -> Option<Self> {
        Self::open_with(root, path, KEY_READ)
    }

    pub fn open_writable(root: HKEY, path: &str) -> Option<Self> {
        Self::open_with(root, path, KEY_READ | KEY_WRITE)
    }

    fn open_with(root: HKEY, path: &str, access: u32) -> Option<Self> {
        let path = wide(path);
        let mut key: HKEY = null_mut();
        // SAFETY: `path` is NUL-terminated and outlives the call.
        let status = unsafe { RegOpenKeyExW(root, path.as_ptr(), 0, access, &mut key) };
        if status == ERROR_SUCCESS {
            Some(Self(key))
        } else {
            None
        }
    }

    pub(super) fn create(root: HKEY, path: &str) -> Option<Self> {
        let path = wide(path);
        let mut key: HKEY = null_mut();
        // SAFETY: `path` is NUL-terminated and outlives the call.
        let status = unsafe {
            RegCreateKeyExW(
                root,
                path.as_ptr(),
                0,
                null(),
                REG_OPTION_NON_VOLATILE,
                KEY_READ | KEY_WRITE,
                null(),
                &mut key,
                null_mut(),
            )
        };
        (status == ERROR_SUCCESS).then_some(Self(key))
    }

    fn read(&self, name: &str, flags: REG_ROUTINE_FLAGS) -> Option<Vec<u8>> {
        self.get(name, flags).ok().map(|(_, bytes)| bytes)
    }

    fn get(
        &self,
        name: &str,
        flags: REG_ROUTINE_FLAGS,
    ) -> Result<(REG_VALUE_TYPE, Vec<u8>), WIN32_ERROR> {
        let name = wide(name);
        let mut kind = 0;
        let mut buffer = Vec::<u8>::new();
        loop {
            let mut size = buffer.len() as u32;
            let data = if buffer.is_empty() {
                null_mut()
            } else {
                buffer.as_mut_ptr().cast::<c_void>()
            };
            // SAFETY: `data` is null or points at `size` writable bytes, and `kind` outlives the call.
            let status = unsafe {
                RegGetValueW(
                    self.0,
                    null(),
                    name.as_ptr(),
                    flags,
                    &mut kind,
                    data,
                    &mut size,
                )
            };
            match status {
                ERROR_SUCCESS if !buffer.is_empty() || size == 0 => {
                    buffer.truncate(size as usize);
                    return Ok((kind, buffer));
                }
                ERROR_SUCCESS | ERROR_MORE_DATA => buffer.resize(size as usize, 0),
                error => return Err(error),
            }
        }
    }

    /// As it is written, with its type. None where there is none.
    pub(super) fn unexpanded(&self, name: &str) -> io::Result<Option<(REG_VALUE_TYPE, String)>> {
        let kinds = RRF_RT_REG_SZ | RRF_RT_REG_EXPAND_SZ | RRF_NOEXPAND;
        match self.get(name, kinds) {
            Ok((kind, bytes)) => match text(&bytes) {
                Some(text) => Ok(Some((kind, text))),
                None => Err(ErrorKind::InvalidData.into()),
            },
            Err(ERROR_FILE_NOT_FOUND) => Ok(None),
            Err(error) => Err(io::Error::from_raw_os_error(error as i32)),
        }
    }

    pub fn dword(&self, name: &str) -> Option<u32> {
        let bytes = self.read(name, RRF_RT_REG_DWORD)?;
        Some(u32::from_le_bytes(bytes.try_into().ok()?))
    }

    pub fn string(&self, name: &str) -> Option<String> {
        text(&self.read(name, RRF_RT_REG_SZ)?)
    }

    pub fn binary(&self, name: &str) -> Option<Vec<u8>> {
        self.read(name, RRF_RT_REG_BINARY)
    }

    pub(super) fn set_string(&self, name: &str, value: &str) -> bool {
        self.set_text(name, REG_SZ, value)
    }

    pub(super) fn set_text(&self, name: &str, kind: REG_VALUE_TYPE, value: &str) -> bool {
        let bytes: Vec<u8> = wide(value)
            .iter()
            .flat_map(|unit| unit.to_le_bytes())
            .collect();
        self.set(name, kind, &bytes)
    }

    pub fn set(&self, name: &str, kind: REG_VALUE_TYPE, data: &[u8]) -> bool {
        let name = wide(name);
        // SAFETY: both buffers outlive the call and `data.len()` bounds the read.
        let status = unsafe {
            RegSetValueExW(
                self.0,
                name.as_ptr(),
                0,
                kind,
                data.as_ptr(),
                data.len() as u32,
            )
        };
        status == ERROR_SUCCESS
    }

    pub fn delete(&self, name: &str) -> bool {
        let name = wide(name);
        // SAFETY: `name` is NUL-terminated and outlives the call.
        let status = unsafe { RegDeleteValueW(self.0, name.as_ptr()) };
        status == ERROR_SUCCESS || status == ERROR_FILE_NOT_FOUND
    }
}

fn text(bytes: &[u8]) -> Option<String> {
    let units: Vec<u16> = bytes
        .as_chunks::<2>()
        .0
        .iter()
        .map(|pair| u16::from_le_bytes(*pair))
        .collect();
    let end = units
        .iter()
        .position(|&unit| unit == 0)
        .unwrap_or(units.len());
    String::from_utf16(&units[..end]).ok()
}

impl Drop for Key {
    fn drop(&mut self) {
        // SAFETY: the handle came from a successful open or create.
        unsafe {
            RegCloseKey(self.0);
        }
    }
}
