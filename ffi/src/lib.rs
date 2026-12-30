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
use headphones::action::Record;
use headphones::{ActionId, CancellationToken, PropertyId, Registry};
use tokio::runtime::{Handle, Runtime};
use tokio::task::JoinHandle;
use tracing_subscriber::EnvFilter;

pub use types::{
    BluetoothState, Choice, ConnectionState, Detail, DeviceStatus, ErrorInfo, ErrorKind, Group, PresetCurve, Property, PropertyKind,
    PropertyValue, Test, TestOutcome, TestResult, TestScore,
};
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
        DeviceUpdates::new(self.manager.watch_devices(), self.runtime().handle().clone())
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
pub struct HeadphonesDevice {
    device: headphones::ManagedDevice,

    /// The one of the manager.
    runtime: Handle,
}

impl HeadphonesDevice {
    fn new(device: headphones::ManagedDevice, runtime: Handle) -> Arc<Self> {
        Arc::new(Self { device, runtime })
    }
}

#[uniffi::export]
impl HeadphonesDevice {
    /// Bluetooth address, which identifies the headphones.
    pub fn address(&self) -> String {
        self.device.address().to_string()
    }

    /// The current status.
    pub fn status(&self) -> DeviceStatus {
        DeviceStatus::from(&self.device.status())
    }

    /// The status whenever anything about the headphones has changed.
    pub fn status_updates(&self) -> Arc<StatusUpdates> {
        StatusUpdates::new(self.device.watch())
    }

    /// Try to connect right away if the last attempt has failed, instead of
    /// waiting for a while.
    pub fn retry(&self) {
        self.device.retry();
    }

    /// Read all values again, as headphones do not report all changes. Only
    /// needed when the values are shown to the user. If the headphones cannot be
    /// reached, the status tells about it.
    pub async fn refresh(&self) {
        if let Err(err) = self.device.refresh().await {
            tracing::debug!(address=%self.device.address(), "failed to refresh: {err}");
        }
    }

    /// Read information that does not change, e.g. serial numbers. Empty if the
    /// headphones cannot be reached.
    pub async fn details(&self) -> Vec<Detail> {
        let description = self.device.status().snapshot.map(|snapshot| snapshot.description().clone());

        match (description, self.device.details().await) {
            (Some(description), Ok(record)) => Detail::from_record(&description.details, &record),
            (_, Err(err)) => {
                tracing::debug!(address=%self.device.address(), "failed to read details: {err}");
                Vec::new()
            },
            (None, _) => Vec::new(),
        }
    }

    /// Change a setting. This starts right away, so that the status contains the
    /// new value once this returns, and the previous one again if it fails.
    ///
    /// Can be called for each step of a control: only the latest value is sent
    /// once the headphones have applied the current one.
    pub fn set(&self, id: String, value: PropertyValue) -> Arc<SettingChange> {
        let change = PropertyId::new(id).map(|id| self.device.set(&id, value.into()));

        // Runs by itself, as it would be discarded if nobody waits for the
        // result otherwise.
        let task = self.runtime.spawn(async {
            match change {
                Ok(change) => change.await,
                Err(_) => Err(headphones::Error::Unsupported),
            }
        });

        Arc::new(SettingChange(tokio::sync::Mutex::new(Some(task))))
    }

    /// Apply a value without storing it, e.g. while the user moves a slider, see
    /// [`Property::is_previewable`]. Call [`Self::set`] once the user is done.
    ///
    /// Can be called for each step like [`Self::set`]. The status does not
    /// contain this value. Failing only means that it cannot be heard yet, so
    /// this does not tell about it.
    pub fn preview(&self, id: String, value: PropertyValue) {
        let Ok(id) = PropertyId::new(id) else { return };
        let preview = self.device.preview(&id, value.into());

        self.runtime.spawn(async move {
            match preview.await {
                Ok(()) | Err(headphones::Error::Cancelled) => {},
                Err(err) => tracing::debug!("failed to preview {id}: {err}"),
            }
        });
    }

    /// Start a test, see [`DeviceStatus::tests`]. Plays the sound needed for it
    /// on the current audio output.
    pub fn run_test(&self, id: String) -> Arc<RunningTest> {
        let stop = CancellationToken::new();

        let task = self.runtime.spawn({
            let (device, stop) = (self.device.clone(), stop.clone());
            async move {
                match run_test(&device, id, stop).await {
                    Ok(results) => TestOutcome::Completed { results },
                    Err(err) => TestOutcome::Failed { error: ErrorInfo::from(&err) },
                }
            }
        });

        Arc::new(RunningTest { stop, task: tokio::sync::Mutex::new(Some(task)) })
    }
}

async fn run_test(
    device: &headphones::ManagedDevice,
    id: String,
    stop: CancellationToken,
) -> Result<Vec<TestResult>, headphones::Error> {
    let id = ActionId::new(id).map_err(|_| headphones::Error::Unsupported)?;
    let snapshot = device.status().snapshot.ok_or(headphones::Error::Unavailable)?;
    let info = snapshot.description().action(&id).ok_or(headphones::Error::Unsupported)?;

    // The default parameters include playing the sound.
    let record = device.run(&id, Record::new(), stop).await?;
    Ok(TestResult::from_record(&info.result, &record))
}


/// A setting being changed. Can be dropped if the result is not of interest.
#[derive(uniffi::Object)]
pub struct SettingChange(tokio::sync::Mutex<Option<JoinHandle<Result<(), headphones::Error>>>>);

#[uniffi::export]
impl SettingChange {
    /// Wait until the headphones have applied the change. Returns why it has
    /// failed, if so. Only returns that once.
    pub async fn error(&self) -> Option<ErrorInfo> {
        let mut task = self.0.lock().await;

        // Cancelled if the manager has been dropped.
        let result = task.as_mut()?.await.unwrap_or(Err(headphones::Error::Cancelled));
        *task = None;

        result.err().map(|err| ErrorInfo::from(&err))
    }
}


/// A test being run. Continues if this is dropped, call [`Self::stop`] if the
/// result is not of interest any more.
#[derive(uniffi::Object)]
pub struct RunningTest {
    stop: CancellationToken,
    task: tokio::sync::Mutex<Option<JoinHandle<TestOutcome>>>,
}

#[uniffi::export]
impl RunningTest {
    /// Stop the test. The headphones are back to normal once [`Self::outcome`]
    /// returns. Does nothing if the test has ended.
    pub fn stop(&self) {
        self.stop.cancel();
    }

    /// Wait until the test has ended. Only returns the outcome once.
    pub async fn outcome(&self) -> Option<TestOutcome> {
        let mut task = self.task.lock().await;

        // Cancelled if the manager has been dropped.
        let outcome = task.as_mut()?.await
            .unwrap_or_else(|_| TestOutcome::Failed { error: ErrorInfo::from(&headphones::Error::Cancelled) });
        *task = None;

        Some(outcome)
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
