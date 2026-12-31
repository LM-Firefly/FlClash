use host::resident::{self, Directories};

#[no_mangle]
pub extern "C" fn flclash_make_way() {
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build();
    let app = std::env::current_exe().unwrap_or_default();
    let places = app.parent().zip(resident::data_directory());
    if let (Some((programs, data)), Ok(runtime)) = (places, runtime) {
        _ = runtime.block_on(resident::make_way(programs, &data));
        let own = resident::portable(programs).map(|folder| Directories::within(&folder).data);
        // Without it the host is about to copy the system's.
        let data = own.filter(|own| own.is_dir()).unwrap_or(data);
        crate::blank::keep(&data);
    }
}
