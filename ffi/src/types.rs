//! Plain data passed to Swift.

use std::time::Duration;

use headphones::{ChargingState, Interruption, Part, Prominence};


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

/// How prominently to show something, see [`headphones::Prominence`].
#[uniffi::remote(Enum)]
pub enum Prominence {
    Main,
    Normal,
    Detail,
    Internal,
}

/// How changing a setting interrupts the connection, see
/// [`headphones::Interruption`].
#[uniffi::remote(Enum)]
pub enum Interruption {
    Reconnect,
    Restart,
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
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct DeviceStatus {
    /// Name, as known to the system.
    pub name: Option<String>,

    /// Name of the model, e.g. `AMIRON 300`. Not known before connecting to the
    /// settings for the first time, or if the model is not supported.
    pub model: Option<String>,

    pub state: ConnectionState,

    /// Last known battery levels. Empty if not known.
    pub battery: Vec<BatteryLevel>,

    /// Settings and states with their last known values, in the order to show
    /// them. Empty if not known.
    pub properties: Vec<Property>,

    /// Tests that can be run right now.
    pub tests: Vec<Test>,

    /// The groups of the properties, tests, and details, in the order to show
    /// them.
    pub groups: Vec<Group>,
}

impl From<&headphones::Status> for DeviceStatus {
    fn from(status: &headphones::Status) -> Self {
        let snapshot = status.snapshot.as_ref();
        let battery = snapshot.and_then(|snapshot| snapshot.battery());

        Self {
            name: status.name.clone(),
            model: snapshot.and_then(|snapshot| match &snapshot.description().model {
                headphones::Model::Known(name) => Some(name.clone()),
                headphones::Model::Unknown(_) => None,
            }),
            state: ConnectionState::from(&status.state),
            battery: battery.iter().flat_map(|battery| &battery.levels).map(BatteryLevel::from).collect(),
            properties: snapshot.iter()
                .flat_map(|snapshot| snapshot.properties())
                .filter_map(|(info, status)| Property::new(info, status))
                .collect(),
            tests: snapshot.iter()
                .flat_map(|snapshot| snapshot.actions())
                .filter(|(_, status)| status.relevant)
                .filter_map(|(info, _)| Test::new(info))
                .collect(),
            groups: snapshot.iter()
                .flat_map(|snapshot| &snapshot.description().groups)
                .map(Group::from)
                .collect(),
        }
    }
}


/// Group of properties and details, see [`headphones::GroupInfo`].
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct Group {
    /// See [`headphones::known::group`].
    pub id: String,

    /// Name to show, e.g. `Voice prompts`.
    pub label: String,
}

impl From<&headphones::GroupInfo> for Group {
    fn from(group: &headphones::GroupInfo) -> Self {
        Self { id: group.id.to_string(), label: group.label.clone() }
    }
}


/// Information about the headphones that does not change, e.g. a serial number.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct Detail {
    pub id: String,

    /// Name including the part this is about, e.g. `Serial number (left bud)`.
    pub label: String,
    pub value: String,
}

impl Detail {
    /// The values of the described fields, without those that are not available.
    pub(crate) fn from_record(
        fields: &[headphones::action::FieldInfo],
        record: &headphones::action::Record,
    ) -> Vec<Self> {
        fields.iter()
            .filter_map(|field| {
                let value = field.kind.label(record.get(&field.id)?);
                Some(Self { id: field.id.to_string(), label: field.info.title(), value })
            })
            .collect()
    }
}


/// A setting or state of the headphones, see [`headphones::PropertyInfo`] and
/// [`headphones::PropertyStatus`].
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct Property {
    /// Stable ID. Properties of different vendors with the same ID have the same
    /// meaning, see [`headphones::known::property`].
    pub id: String,

    /// Short name, e.g. `Wind noise reduction`.
    pub label: String,

    /// Description, e.g. for tooltips.
    pub description: Option<String>,

    /// What this belongs to, see [`headphones::known::group`].
    pub group: Option<String>,

    /// Heading within the group, for those with many properties.
    pub heading: Option<String>,

    /// Part this is about, if there is a separate one with the same label for
    /// each part, e.g. for the actions of a gesture.
    pub part: Option<Part>,

    pub prominence: Prominence,

    /// Whether this can be changed. Otherwise, it is only reported by the
    /// headphones.
    pub is_setting: bool,

    pub kind: PropertyKind,

    /// The value to show: the one it is being changed to, or otherwise the last
    /// known one, if there is any.
    pub value: Option<PropertyValue>,

    /// The value as text, e.g. with its unit.
    pub value_label: Option<String>,

    /// Whether this is being changed to that value.
    pub is_pending: bool,

    /// Whether the headphones can apply values without storing them, e.g. while
    /// the user moves a slider. Otherwise, change the setting right away.
    pub has_preview: bool,

    /// Whether they can do so right now. Has no effect otherwise.
    pub is_previewable: bool,

    /// Why the setting cannot be changed right now, if so.
    pub blocked: Option<String>,

    /// Whether changing the setting interrupts the connection.
    pub interruption: Option<Interruption>,

    /// Whether this is of any use right now. Should be hidden otherwise.
    pub is_relevant: bool,
}

impl Property {
    /// Returns nothing if this has a type that the app does not support yet.
    fn new(info: &headphones::PropertyInfo, status: &headphones::PropertyStatus) -> Option<Self> {
        Some(Self {
            id: info.id.to_string(),
            label: info.info.label.clone(),
            description: info.info.description.clone(),
            group: info.info.group.as_ref().map(ToString::to_string),
            heading: info.info.heading.clone(),
            part: info.info.part,
            prominence: info.info.prominence,
            is_setting: info.is_setting(),
            kind: PropertyKind::new(&info.kind)?,
            value: status.shown().and_then(PropertyValue::new),
            value_label: status.shown().map(|value| info.label(value)),
            is_pending: status.pending.is_some(),
            has_preview: info.access.preview,
            is_previewable: status.previewable,
            blocked: status.blocked.clone(),
            interruption: info.interruption,
            is_relevant: status.relevant,
        })
    }
}

/// Type of a property, see [`headphones::ValueKind`].
#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum PropertyKind {
    /// On or off.
    Switch,

    /// One of the given choices.
    Choice { choices: Vec<Choice> },

    /// A whole number, in the given range if there is any.
    Int { min: Option<i64>, max: Option<i64> },

    /// A number, in the given range if there is any, and in steps from the lowest
    /// one if there are any.
    Float { min: Option<f64>, max: Option<f64>, step: Option<f64> },

    /// Any combination of the given choices, with at least `min` of them.
    Flags { choices: Vec<Choice>, min: u32 },

    /// Text with the given length as UTF-8.
    Text { min_bytes: u32, max_bytes: Option<u32> },

    /// Gains of the bands of an EQ in dB, in the given range, and in steps from
    /// the lowest one if there are any.
    Gains {
        /// Names of the bands, e.g. `100 Hz`, from low to high frequencies.
        bands: Vec<String>,
        min: f32,
        max: f32,
        step: Option<f32>,

        /// Curves of the presets, as far as these are known.
        presets: Vec<PresetCurve>,
    },
}

impl PropertyKind {
    fn new(kind: &headphones::ValueKind) -> Option<Self> {
        use headphones::ValueKind as Kind;

        match kind {
            // Only differ in how the value is called.
            Kind::Switch | Kind::Bool => Some(Self::Switch),
            Kind::Choice(choices) => Some(Self::Choice { choices: choices.iter().map(Choice::from).collect() }),
            Kind::Int { min, max, .. } => Some(Self::Int { min: *min, max: *max }),
            Kind::Float { min, max, step, .. } => Some(Self::Float { min: *min, max: *max, step: *step }),
            Kind::Flags { choices, min } => {
                Some(Self::Flags { choices: choices.iter().map(Choice::from).collect(), min: *min })
            },
            Kind::Text { min_bytes, max_bytes } => Some(Self::Text { min_bytes: *min_bytes, max_bytes: *max_bytes }),
            Kind::Gains { bands, min, max, step, presets } => Some(Self::Gains {
                bands: bands.iter().map(|band| band.label.clone()).collect(),
                min: *min,
                max: *max,
                step: *step,
                presets: presets.iter().map(PresetCurve::from).collect(),
            }),
            _ => None,
        }
    }
}

/// Curve of a preset of an EQ, see [`headphones::EqPresetCurve`].
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct PresetCurve {
    /// Name of the [`Choice`] for the preset.
    pub preset: String,

    /// Gains in dB, one for each band.
    pub gains: Vec<f32>,
}

impl From<&headphones::EqPresetCurve> for PresetCurve {
    fn from(curve: &headphones::EqPresetCurve) -> Self {
        Self { preset: curve.preset.to_string(), gains: curve.gains.clone() }
    }
}

/// See [`headphones::value::Choice`].
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct Choice {
    /// Used as value.
    pub number: u32,

    /// Stable name, see [`headphones::known::choice`].
    pub name: String,

    /// Name to show, e.g. `Transparency`.
    pub label: String,

    /// Description, e.g. for tooltips.
    pub description: Option<String>,

    /// Whether this is only reported by the headphones and cannot be selected.
    pub is_read_only: bool,
}

impl From<&headphones::value::Choice> for Choice {
    fn from(choice: &headphones::value::Choice) -> Self {
        Self {
            number: choice.number,
            name: choice.name.to_string(),
            label: choice.label.clone(),
            description: choice.description.clone(),
            is_read_only: choice.read_only,
        }
    }
}

/// Value of a property, matching its [`PropertyKind`].
#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum PropertyValue {
    Switch { is_on: bool },

    /// Number of a choice. Headphones may report ones that are not offered.
    Choice { number: u32 },

    Int { value: i64 },

    Float { value: f64 },

    /// Numbers of the choices that are set.
    Flags { numbers: Vec<u32> },

    Text { text: String },

    Gains { gains: Vec<f32> },
}

impl PropertyValue {
    fn new(value: &headphones::Value) -> Option<Self> {
        use headphones::Value;

        match value {
            Value::Bool(is_on) => Some(Self::Switch { is_on: *is_on }),
            Value::Choice(number) => Some(Self::Choice { number: *number }),
            Value::Int(value) => Some(Self::Int { value: *value }),
            Value::Float(value) => Some(Self::Float { value: *value }),
            Value::Flags(numbers) => Some(Self::Flags { numbers: numbers.clone() }),
            Value::Text(text) => Some(Self::Text { text: text.clone() }),
            Value::Gains(gains) => Some(Self::Gains { gains: gains.clone() }),
            _ => None,
        }
    }
}

impl From<PropertyValue> for headphones::Value {
    fn from(value: PropertyValue) -> Self {
        match value {
            PropertyValue::Switch { is_on } => Self::Bool(is_on),
            PropertyValue::Choice { number } => Self::Choice(number),
            PropertyValue::Int { value } => Self::Int(value),
            PropertyValue::Float { value } => Self::Float(value),
            PropertyValue::Flags { numbers } => Self::Flags(numbers),
            PropertyValue::Text { text } => Self::Text(text),
            PropertyValue::Gains { gains } => Self::Gains(gains),
        }
    }
}


/// A test the headphones can run, e.g. of the fit of the eartips. This is a
/// [`headphones::ActionInfo`] with results, there are no other actions in the
/// app yet.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct Test {
    /// See [`headphones::known::action`].
    pub id: String,

    /// Short name, e.g. `Eartip fit test`.
    pub label: String,

    /// Description, including what the user needs to do.
    pub description: Option<String>,

    /// What this belongs to, see [`headphones::known::group`].
    pub group: Option<String>,

    /// How long this takes at most, if known.
    pub duration: Option<Duration>,
}

impl Test {
    /// Returns nothing for other actions, and for those not meant for users.
    fn new(info: &headphones::ActionInfo) -> Option<Self> {
        if info.result.is_empty() || info.info.prominence == Prominence::Internal {
            return None;
        }

        Some(Self {
            id: info.id.to_string(),
            label: info.info.label.clone(),
            description: info.info.description.clone(),
            group: info.info.group.as_ref().map(ToString::to_string),
            duration: info.duration,
        })
    }
}

/// Verdict of a test for a part of the headphones.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct TestResult {
    pub id: String,

    /// What this is about, e.g. `Left bud`.
    pub label: String,

    /// The verdict, e.g. `good`, and what to do about it as description.
    pub verdict: Choice,

    /// What the verdict is based on.
    pub scores: Vec<TestScore>,
}

/// Something measured by a test, e.g. how well an eartip fits.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct TestScore {
    pub id: String,
    pub label: String,
    pub value: String,

    /// Description, e.g. which values are good.
    pub description: Option<String>,
}

impl TestResult {
    /// The verdicts in the result of a test: the first choice for each part. The
    /// numbers are the scores they are based on, without those not available.
    pub(crate) fn from_record(
        fields: &[headphones::action::FieldInfo],
        record: &headphones::action::Record,
    ) -> Vec<Self> {
        use headphones::{Value, ValueKind};

        fields.iter()
            .filter_map(|part| {
                let (ValueKind::Record(fields), Value::Record(values)) = (&part.kind, record.get(&part.id)?) else {
                    return None;
                };

                let verdict = fields.iter().find_map(|field| match (&field.kind, values.get(&field.id)?) {
                    (ValueKind::Choice(choices), Value::Choice(number)) => choices.iter().find(|c| c.number == *number),
                    _ => None,
                })?;

                let scores = fields.iter()
                    .filter(|field| matches!(field.kind, ValueKind::Int { .. } | ValueKind::Float { .. }))
                    .filter_map(|field| Some(TestScore {
                        id: field.id.to_string(),
                        label: field.info.title(),
                        value: field.kind.label(values.get(&field.id)?),
                        description: field.info.description.clone(),
                    }))
                    .collect();

                Some(Self { id: part.id.to_string(), label: part.info.title(), verdict: verdict.into(), scores })
            })
            .collect()
    }
}

/// How a test has ended.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum TestOutcome {
    Completed { results: Vec<TestResult> },

    /// With [`ErrorKind::Cancelled`] if it has been stopped.
    Failed { error: ErrorInfo },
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

    /// The headphones refuse this, e.g. as they are not worn.
    Rejected,

    /// Replaced by a newer change, so there is nothing to tell the user.
    Cancelled,

    Other,
}

impl From<headphones::ErrorKind> for ErrorKind {
    fn from(kind: headphones::ErrorKind) -> Self {
        match kind {
            headphones::ErrorKind::NotAccepted => Self::NotAccepted,
            headphones::ErrorKind::NoResponse => Self::NoResponse,
            headphones::ErrorKind::Rejected => Self::Rejected,
            headphones::ErrorKind::Cancelled => Self::Cancelled,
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

    #[test]
    fn test_property() {
        use headphones::{known, Access, Info, Prominence, PropertyInfo, PropertyStatus, Value, ValueKind};

        let info = |kind| PropertyInfo::new(
            known::property::ANC_MODE,
            Info::new("Mode").group(known::group::NOISE_CONTROL).prominence(Prominence::Main),
            kind,
            Access::SETTING,
        );

        let status = PropertyStatus {
            value: Some(Value::Int(1)),
            pending: Some(Value::Int(2)),
            blocked: Some("Needs both earbuds.".into()),
            previewable: false,
            relevant: true,
        };

        let level = info(ValueKind::Int { min: Some(0), max: Some(5), unit: None });
        let property = Property::new(&level, &status).unwrap();
        assert_eq!((property.id.as_str(), property.group.as_deref()), ("anc-mode", Some("noise-control")));
        assert_eq!((property.prominence, property.value_label.as_deref()), (Prominence::Main, Some("2")));
        assert!(property.is_setting && property.is_relevant && property.is_pending);
        assert!(!property.has_preview && !property.is_previewable);
        assert_eq!(property.kind, PropertyKind::Int { min: Some(0), max: Some(5) });
        assert_eq!(property.value, Some(PropertyValue::Int { value: 2 }));
        assert_eq!(property.blocked.as_deref(), Some("Needs both earbuds."));

        let bands = [100.0, 1000.0].map(headphones::eq::EqBandInfo::with_frequency).to_vec();
        let presets = vec![headphones::EqPresetCurve {
            preset: headphones::ChoiceName::from_static("bass"),
            gains: vec![4.5, 0.0],
        }];
        let gains = PropertyKind::new(&ValueKind::Gains { bands, min: -6.0, max: 6.0, step: Some(0.5), presets });
        let bands = vec!["100 Hz".into(), "1 kHz".into()];
        let presets = vec![PresetCurve { preset: "bass".into(), gains: vec![4.5, 0.0] }];
        assert_eq!(gains, Some(PropertyKind::Gains { bands, min: -6.0, max: 6.0, step: Some(0.5), presets }));

        // Not supported yet.
        assert_eq!(Property::new(&info(ValueKind::Record(vec![])), &status), None);
    }

    #[test]
    fn test_details() {
        use headphones::action::Record;
        use headphones::known::detail::{firmware, firmware_info};
        use headphones::Value;

        // Without the ones that are not available.
        let fields = [firmware_info(Part::Left), firmware_info(Part::Right)];
        let record = Record::new().with(firmware(Part::Left), Value::Text("1.2".into()));
        let details = Detail::from_record(&fields, &record);

        let expected = Detail {
            id: "firmware-left".into(),
            label: "Firmware version (left bud)".into(),
            value: "1.2".into(),
        };
        assert_eq!(details, [expected]);
    }

    #[test]
    fn test_test() {
        use headphones::action::{ActionInfo, FieldInfo, Record};
        use headphones::value::Choice;
        use headphones::{known, ChoiceName, FieldId, Info, Value, ValueKind};

        let (seal, score) = (FieldId::from_static("seal"), FieldId::from_static("score"));
        let (left, right) = (FieldId::from_static("left"), FieldId::from_static("right"));

        let choice = |number, name| Choice {
            number,
            name: ChoiceName::from_static(name),
            label: name.into(),
            description: None,
            read_only: false,
        };
        let fields = || vec![
            FieldInfo::new(score.clone(), "Score", ValueKind::Float { min: None, max: None, step: None, unit: None }),
            FieldInfo::new(seal.clone(), "Seal", ValueKind::Choice(vec![choice(0, "good"), choice(1, "bad")])),
        ];
        let info = ActionInfo {
            id: known::action::EARTIP_FIT_TEST,
            info: Info::new("Test").group(known::group::WEARING),
            params: vec![],
            result: vec![
                FieldInfo::record(left.clone(), "Left bud", fields()),
                FieldInfo::record(right, "Right bud", fields()),
            ],
            duration: Some(Duration::from_secs(40)),
            recovery: None,
        };

        let test = Test::new(&info).unwrap();
        assert_eq!((test.id.as_str(), test.group.as_deref()), ("eartip-fit-test", Some("wearing")));
        assert_eq!(test.duration, Some(Duration::from_secs(40)));

        // The verdicts, without parts that have none.
        let bud = Record::new().with(score, Value::Float(7.0)).with(seal, Value::Choice(1));
        let results = TestResult::from_record(&info.result, &Record::new().with(left, Value::Record(bud)));
        assert_eq!(results.len(), 1);
        assert_eq!((results[0].label.as_str(), results[0].verdict.name.as_str()), ("Left bud", "bad"));
        assert_eq!(results[0].scores.len(), 1);
        assert_eq!((results[0].scores[0].label.as_str(), results[0].scores[0].value.as_str()), ("Score", "7"));

        // Not a test, or not for users.
        assert_eq!(Test::new(&ActionInfo { result: vec![], ..info.clone() }), None);
        let internal = Info { prominence: Prominence::Internal, ..info.info.clone() };
        assert_eq!(Test::new(&ActionInfo { info: internal, ..info }), None);
    }

    #[test]
    fn test_value() {
        use headphones::Value;

        let values = [
            Value::Bool(true),
            Value::Choice(3),
            Value::Int(-1),
            Value::Float(0.5),
            Value::Flags(vec![1, 2]),
            Value::Text("a".into()),
            Value::Gains(vec![0.5, -1.0]),
        ];

        for value in values {
            assert_eq!(Value::from(PropertyValue::new(&value).unwrap()), value);
        }
        assert_eq!(PropertyValue::new(&Value::Record(Default::default())), None);
    }
}
