//! Objects that provide a value whenever it has changed.

use std::sync::Arc;

use headphones::CancellationToken;
use tokio::runtime::Handle;
use tokio::sync::{watch, Mutex};

use crate::types::{BluetoothState, DeviceStatus};
use crate::HeadphonesDevice;


struct Updates<T> {
    receiver: Mutex<watch::Receiver<T>>,
    closed: CancellationToken,
}

impl<T> Updates<T> {
    fn new(mut receiver: watch::Receiver<T>) -> Self {
        receiver.mark_changed();
        Self { receiver: Mutex::new(receiver), closed: CancellationToken::new() }
    }

    /// Wait for the next value, converted with the given function. This must
    /// not use what is being watched, as the value is locked in the meantime.
    async fn next<U>(&self, convert: impl FnOnce(&T) -> U) -> Option<U> {
        let mut receiver = self.receiver.lock().await;

        tokio::select! {
            biased;
            () = self.closed.cancelled() => return None,
            changed = receiver.changed() => changed.ok()?,
        }

        Some(convert(&receiver.borrow_and_update()))
    }
}

/// Define an object providing updates, as these cannot be generic. It can have
/// additional fields, for use when converting the values.
macro_rules! updates {
    (
        $(#[$attr:meta])*
        $name:ident $({ $($field:ident: $field_ty:ty),* })?: $value:ty => $output:ty, $convert:expr
    ) => {
        $(#[$attr])*
        #[derive(uniffi::Object)]
        pub struct $name {
            updates: Updates<$value>,
            $($($field: $field_ty,)*)?
        }

        impl $name {
            pub(crate) fn new(receiver: watch::Receiver<$value>, $($($field: $field_ty,)*)?) -> Arc<Self> {
                Arc::new(Self { updates: Updates::new(receiver), $($($field,)*)? })
            }
        }

        #[uniffi::export]
        impl $name {
            /// The current value when called for the first time, and then the
            /// latest one once it has changed. Returns nothing once this has
            /// been closed, or if there will not be any more changes.
            pub async fn next(&self) -> Option<$output> {
                let Self { updates, $($($field,)*)? } = self;
                updates.next($convert).await
            }

            /// Stop waiting for changes, also if that is being done right now.
            pub fn close(&self) {
                self.updates.closed.cancel();
            }
        }
    };
}

updates! {
    /// See [`HeadphonesManager::bluetooth_updates`](crate::HeadphonesManager::bluetooth_updates).
    BluetoothUpdates: headphones::BluetoothState => BluetoothState, |state| state.into()
}

updates! {
    /// See [`HeadphonesManager::device_updates`](crate::HeadphonesManager::device_updates).
    DeviceUpdates { runtime: Handle }: Vec<headphones::ManagedDevice> => Vec<Arc<HeadphonesDevice>>,
    |devices| devices.iter().map(|device| HeadphonesDevice::new(device.clone(), runtime.clone())).collect()
}

updates! {
    /// See [`HeadphonesDevice::status_updates`].
    StatusUpdates: headphones::Status => DeviceStatus, |status| status.into()
}


#[cfg(test)]
mod test {
    use super::*;

    /// Values that have been replaced already are skipped.
    #[tokio::test]
    async fn test_updates() {
        let (sender, receiver) = watch::channel(1);
        let updates = Updates::new(receiver);
        let next = || updates.next(|value| *value);

        assert_eq!(next().await, Some(1));
        sender.send(2).unwrap();
        sender.send(3).unwrap();
        assert_eq!(next().await, Some(3));

        // The last value is still reported.
        sender.send(4).unwrap();
        drop(sender);
        assert_eq!(next().await, Some(4));
        assert_eq!(next().await, None);
    }

    #[tokio::test]
    async fn test_close() {
        let (_sender, receiver) = watch::channel(());
        let updates = Updates::new(receiver);
        updates.next(|()| ()).await.unwrap();

        let (next, ()) = tokio::join!(updates.next(|()| ()), async { updates.closed.cancel() });
        assert_eq!(next, None);
    }
}
