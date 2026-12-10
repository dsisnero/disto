// Diagnostic: list peripherals the OS is already connected to.
// Run with: cargo run --release --example connected --manifest-path native/disto_ble/Cargo.toml
use btleplug::api::{Central, Manager as _, Peripheral as _, RetrievePeripheralsOptions};
use btleplug::platform::Manager;
use uuid::Uuid;

fn main() {
    let rt = tokio::runtime::Builder::new_multi_thread()
        .enable_time()
        .build()
        .expect("runtime");
    rt.block_on(async {
        let manager = Manager::new().await.expect("manager");
        let adapter = manager.adapters().await.expect("adapters").remove(0);

        for service in [
            "3ab10100-f831-4395-b29d-570977d5bf94",
            "00001812-0000-1000-8000-00805f9b34fb",
        ] {
            let options = RetrievePeripheralsOptions {
                identifiers: None,
                services: Some(vec![Uuid::parse_str(service).unwrap()]),
            };
            match adapter.retrieve_peripherals(options).await {
                Ok(list) => {
                    println!("{service}: {} peripheral(s)", list.len());
                    for peripheral in list {
                        println!(
                            "  id={} properties={:?}",
                            peripheral.id(),
                            peripheral.properties().await
                        );
                    }
                }
                Err(error) => println!("{service}: error {error}"),
            }
        }
    });
}
