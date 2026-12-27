//! Plain data passed to Swift.

use std::time::Duration;

use headphones::{ChargingState, Part};


/// Part of the headphones, e.g. a bud of earbuds.
#[uniffi::remote(Enum)]
pub enum Part {
    Device,
    Left,
    Right,
    Case,
}

/// Whether a battery is being charged.
#[uniffi::remote(Enum)]
pub enum ChargingState {
    NotCharging,
    Charging,
    ChargingWirelessly,
}

/// Battery level of a part of the headphones.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct BatteryLevel {
    pub part: Part,

    /// Level in percent. Not known e.g. for a closed case, or the buds in it.
    pub percent: Option<u8>,

    /// Whether the battery is being charged, if reported.
    pub charging: Option<ChargingState>,

    /// Remaining time of use, if reported.
    pub remaining: Option<Duration>,
}

impl From<&headphones::BatteryLevel> for BatteryLevel {
    fn from(level: &headphones::BatteryLevel) -> Self {
        Self {
            part: level.part,
            percent: level.percent,
            charging: level.charging,
            remaining: level.remaining,
        }
    }
}


/// Whether Bluetooth can be used, see [`headphones::BluetoothState`].
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum BluetoothState {
    /// Not known yet, e.g. while waiting for the user to allow using it.
    Unknown,

    On,
    Off,

    /// The user does not allow the app to use Bluetooth. The manager has
    /// stopped, and has to be started again after changing this.
    NotPermitted,

    /// Bluetooth cannot be used for another reason. The manager tries again
    /// after a while.
    Unavailable { error: ErrorInfo },
}

impl From<&headphones::BluetoothState> for BluetoothState {
    fn from(state: &headphones::BluetoothState) -> Self {
        use headphones::BluetoothState as State;

        match state {
            State::Unknown => Self::Unknown,
            State::On => Self::On,
            State::Off => Self::Off,
            State::NotPermitted => Self::NotPermitted,
            State::Unavailable { error } => Self::Unavailable { error: ErrorInfo::from(&**error) },
        }
    }
}


/// Whether the headphones can be used, see [`headphones::ConnectionState`].
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum ConnectionState {
    /// Not connected to this Mac.
    Disconnected,

    /// Connected to this Mac, and connecting to their settings or reading them.
    Connecting {
        /// Why the last attempt has failed, if there was one.
        error: Option<ErrorInfo>,
    },

    /// Connecting to their settings has failed. The manager tries again after a
    /// while.
    Failed { error: ErrorInfo },

    /// All values are up to date.
    Ready,
}

impl From<&headphones::ConnectionState> for ConnectionState {
    fn from(state: &headphones::ConnectionState) -> Self {
        use headphones::ConnectionState as State;

        match state {
            State::Disconnected => Self::Disconnected,
            State::Connecting { error } => Self::Connecting { error: error.as_deref().map(ErrorInfo::from) },
            State::Failed { error } => Self::Failed { error: ErrorInfo::from(&**error) },
            State::Ready => Self::Ready,
        }
    }
}


/// Everything the app shows about headphones, see [`headphones::Status`].
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct DeviceStatus {
    /// Name, as known to the system.
    pub name: Option<String>,

    pub state: ConnectionState,

    /// Last known battery levels. Empty if not known.
    pub battery: Vec<BatteryLevel>,
}

impl From<&headphones::Status> for DeviceStatus {
    fn from(status: &headphones::Status) -> Self {
        let battery = status.snapshot.as_ref().and_then(|snapshot| snapshot.battery());

        Self {
            name: status.name.clone(),
            state: ConnectionState::from(&status.state),
            battery: battery.iter().flat_map(|battery| &battery.levels).map(BatteryLevel::from).collect(),
        }
    }
}


/// What went wrong.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct ErrorInfo {
    pub kind: ErrorKind,

    /// Description in English, mostly useful for finding problems.
    pub message: String,
}

impl From<&headphones::Error> for ErrorInfo {
    fn from(err: &headphones::Error) -> Self {
        Self { kind: err.kind().into(), message: err.to_string() }
    }
}

/// Kinds of errors that the app tells apart, see [`headphones::ErrorKind`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum ErrorKind {
    /// The headphones do not accept a connection, likely as they are in use by
    /// another app. This is not certain.
    NotAccepted,

    /// The headphones do not respond.
    NoResponse,

    Other,
}

impl From<headphones::ErrorKind> for ErrorKind {
    fn from(kind: headphones::ErrorKind) -> Self {
        match kind {
            headphones::ErrorKind::NotAccepted => Self::NotAccepted,
            headphones::ErrorKind::NoResponse => Self::NoResponse,
            _ => Self::Other,
        }
    }
}


#[cfg(test)]
mod test {
    use std::sync::Arc;

    use super::*;

    #[test]
    fn test_connection_state() {
        let error = Arc::new(headphones::Error::NoResponse);
        let info = ErrorInfo { kind: ErrorKind::NoResponse, message: error.to_string() };

        let state = headphones::ConnectionState::Connecting { error: Some(error.clone()) };
        assert_eq!(ConnectionState::from(&state), ConnectionState::Connecting { error: Some(info.clone()) });

        let state = headphones::ConnectionState::Failed { error };
        assert_eq!(ConnectionState::from(&state), ConnectionState::Failed { error: info });
    }
}
