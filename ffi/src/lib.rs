//! Swift bindings for the [`headphones`] crate, generated with UniFFI.
//!
//! This follows the interface of the crate, but only covers what the app uses.
//! It does not depend on the runtime of the caller: the manager runs on its own
//! one, and async functions can be awaited from anywhere.
//!
//! Anything that changes is provided by an object with an async function `next`,
//! which returns the current value first, and then the latest one whenever it
//! has changed.

mod types;
mod updates;

use std::sync::{Arc, Mutex};

use headphones::rfcomm;
use headphones::{CancellationToken, Registry};
use tokio::runtime::Runtime;
use tokio::task::JoinHandle;
use tracing_subscriber::EnvFilter;

pub use types::{BluetoothState, ConnectionState, DeviceStatus, ErrorInfo, ErrorKind};
pub use updates::{BluetoothUpdates, DeviceUpdates, StatusUpdates};

uniffi::setup_scaffolding!();


/// Print log messages to stderr, as configured with `RUST_LOG`. Only warnings
/// and errors by default. Does nothing if called again.
#[uniffi::export]
pub fn start_logging() {
    let filter = EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("warn"));

    let _ = tracing_subscriber::fmt()
        .with_env_filter(filter)
        .with_writer(std::io::stderr)
        .try_init();
}


/// Finds supported headphones and stays connected to them while running, see
/// [`headphones::Manager`].
#[derive(uniffi::Object)]
pub struct HeadphonesManager {
    manager: headphones::Manager,

    /// Only `None` while being dropped.
    runtime: Option<Runtime>,

    running: Mutex<Option<Running>>,
}

struct Running {
    stop: CancellationToken,
    task: JoinHandle<()>,
}

#[uniffi::export]
impl HeadphonesManager {
    /// Create a manager, which does not do anything until it is started.
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        Self::with_registry(Registry::with_builtin())
    }

    /// Start looking for headphones. The first time, this asks the user to allow
    /// using Bluetooth. Does nothing if running already, but has to be called
    /// again to try again once the state is `notPermitted`.
    pub fn start(&self) {
        let mut running = self.running.lock().unwrap();
        if running.as_ref().is_some_and(|running| !running.task.is_finished()) {
            return;
        }

        let stop = CancellationToken::new();
        let task = self.runtime().spawn({
            let (manager, stop) = (self.manager.clone(), stop.clone());
            async move {
                if let Err(err) = manager.run(stop).await {
                    tracing::warn!("stopped looking for headphones: {err}");
                }
            }
        });

        *running = Some(Running { stop, task });
    }

    /// Disconnect from all headphones, after restoring their normal operation.
    /// Has to be awaited before the app exits: macOS may otherwise block the
    /// connection for all apps until the headphones disconnect. The event loop
    /// of the main thread has to keep running in the meantime.
    pub async fn stop(&self) {
        let running = self.running.lock().unwrap().take();

        let task = self.runtime().spawn(async {
            if let Some(Running { stop, task }) = running {
                stop.cancel();
                let _ = task.await;
            }

            if let Err(err) = rfcomm::wait_closed().await {
                tracing::warn!("failed to wait until all connections are closed: {err}");
            }
        });

        let _ = task.await;
    }

    /// Whether Bluetooth can be used.
    pub fn bluetooth_updates(&self) -> Arc<BluetoothUpdates> {
        BluetoothUpdates::new(self.manager.watch_bluetooth())
    }

    /// The supported headphones that have been found.
    pub fn device_updates(&self) -> Arc<DeviceUpdates> {
        DeviceUpdates::new(self.manager.watch_devices())
    }
}

impl HeadphonesManager {
    fn with_registry(registry: Registry) -> Arc<Self> {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .thread_name("headphones")
            .enable_all()
            .build()
            .expect("failed to start runtime");

        Arc::new(Self {
            manager: headphones::Manager::new(registry, []),
            runtime: Some(runtime),
            running: Mutex::new(None),
        })
    }

    fn runtime(&self) -> &Runtime {
        self.runtime.as_ref().expect("only taken when dropped")
    }
}

impl Drop for HeadphonesManager {
    fn drop(&mut self) {
        // Dropping it would wait for its tasks, which must not be done in async
        // functions, and those may be the last ones to use this.
        if let Some(runtime) = self.runtime.take() {
            runtime.shutdown_background();
        }
    }
}


/// Headphones found by the manager, see [`headphones::ManagedDevice`]. There may
/// be several objects for the same ones, use the address to compare them.
#[derive(uniffi::Object)]
pub struct HeadphonesDevice(headphones::ManagedDevice);

#[uniffi::export]
impl HeadphonesDevice {
    /// Bluetooth address, which identifies the headphones.
    pub fn address(&self) -> String {
        self.0.address().to_string()
    }

    /// The current status.
    pub fn status(&self) -> DeviceStatus {
        DeviceStatus::from(&self.0.status())
    }

    /// The status whenever anything about the headphones has changed.
    pub fn status_updates(&self) -> Arc<StatusUpdates> {
        StatusUpdates::new(self.0.watch())
    }

    /// Try to connect right away if the last attempt has failed, instead of
    /// waiting for a while.
    pub fn retry(&self) {
        self.0.retry();
    }

    /// Read all values again, as headphones do not report all changes. Only
    /// needed when the values are shown to the user. If the headphones cannot be
    /// reached, the status tells about it.
    pub async fn refresh(&self) {
        if let Err(err) = self.0.refresh().await {
            tracing::debug!(address=%self.0.address(), "failed to refresh: {err}");
        }
    }
}


#[cfg(test)]
mod test {
    use std::time::Duration;

    use tokio::time::timeout;

    use super::*;

    /// Does not access Bluetooth unless it has been started.
    #[tokio::test]
    async fn test_not_started() {
        let manager = HeadphonesManager::with_registry(Registry::with_builtin());

        let bluetooth = manager.bluetooth_updates();
        assert_eq!(bluetooth.next().await, Some(BluetoothState::Unknown));
        assert!(manager.device_updates().next().await.unwrap().is_empty());

        // There are no changes until it is closed.
        let next = bluetooth.next();
        assert!(timeout(Duration::from_millis(50), next).await.is_err());
        bluetooth.close();
        assert_eq!(bluetooth.next().await, None);

        // Dropped in an async function.
        drop(manager);
    }
}
