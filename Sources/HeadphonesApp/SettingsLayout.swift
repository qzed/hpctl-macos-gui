import HeadphonesCore

/// Section of the settings window, i.e. a group of properties.
struct SettingsSection: Identifiable, Equatable {
    let id: String
    let label: String
    let rows: [SettingsRow]

    /// Rarely needed, so folded away.
    let details: [SettingsRow]

    /// The details by their headings, if these are nothing but switches.
    var table: [(heading: String?, switches: [Property])]? {
        var table: [(heading: String?, switches: [Property])] = []

        for row in details {
            guard case .single(let property) = row, case .switch = property.kind, property.interruption == nil else {
                return nil
            }
            if let index = table.firstIndex(where: { $0.heading == property.heading }) {
                table[index].switches.append(property)
            } else {
                table.append((property.heading, [property]))
            }
        }
        return table.isEmpty ? nil : table
    }

    /// Why some of the settings cannot be changed right now.
    var blocked: [String] {
        (rows + details).flatMap(\.properties).compactMap(\.blocked).reduce(into: []) {
            if !$0.contains($1) { $0.append($1) }
        }
    }
}

enum SettingsRow: Identifiable, Equatable {
    /// The same setting for the left and the right side.
    struct Sides: Identifiable, Equatable {
        let label: String
        var left: Property?
        var right: Property?

        var id: String { label }
    }

    case single(Property)

    /// Settings for both sides that follow each other.
    case sides([Sides])

    case test(Test)

    var id: String {
        switch self {
        case .single(let property): property.id
        case .sides(let sides): "sides-\(sides[0].label)"
        case .test(let test): test.id
        }
    }

    var properties: [Property] {
        switch self {
        case .single(let property): [property]
        case .sides(let sides): sides.flatMap { [$0.left, $0.right].compactMap { $0 } }
        case .test: []
        }
    }
}

extension DeviceStatus {
    /// The name, if the headphones can be renamed.
    var nameProperty: Property? { properties.first { $0.id == KnownProperty.name && $0.isSetting && $0.value != nil } }

    /// Everything that is not in the menu, in the order given by the headphones, with
    /// tests last in each section. Without the name, which is shown at the top.
    var settings: [SettingsSection] {
        groups.compactMap { group in
            let shown = properties.filter {
                $0.group == group.id && $0.isRelevant && $0.value != nil && $0.id != KnownProperty.name && !isInMenu($0)
            }

            let section = SettingsSection(
                id: group.id,
                label: group.label,
                rows: rows(shown.filter { $0.prominence == .main || $0.prominence == .normal })
                    + tests.filter { $0.group == group.id }.map(SettingsRow.test),
                details: rows(shown.filter { $0.prominence == .detail && $0.isSetting })
            )
            return section.rows.isEmpty && section.details.isEmpty ? nil : section
        }
    }

    private func isInMenu(_ property: Property) -> Bool {
        property.prominence == .main && [KnownGroup.noiseControl, KnownGroup.equalizer].contains(property.group)
    }

    private func rows(_ properties: [Property]) -> [SettingsRow] {
        properties.reduce(into: []) { rows, property in
            guard property.part == .left || property.part == .right else {
                rows.append(.single(property))
                return
            }

            // Next to the same one for the other side, which may come later.
            let index = rows.firstIndex { if case .sides = $0 { true } else { false } }
            var sides: [SettingsRow.Sides] = []
            if let index, case .sides(let existing) = rows[index] { sides = existing }

            let position = sides.firstIndex { $0.label == property.label } ?? sides.endIndex
            if position == sides.endIndex { sides.append(.init(label: property.label)) }
            if property.part == .left { sides[position].left = property } else { sides[position].right = property }

            if let index { rows[index] = .sides(sides) } else { rows.append(.sides(sides)) }
        }
    }
}
