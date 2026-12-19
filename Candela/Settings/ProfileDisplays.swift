import SwiftUI

/// The same brightness snapshot in the library and both editors. Expanding
/// the editor adds capture choices, never live display controls.
struct ProfileDisplays: View {
  let model: AppModel
  let sources: [ProfileSource]
  var selection: Binding<Set<String>>? = nil
  var choices: Binding<[String: Set<ProfileControl>]>? = nil
  var controls: [ProfileControl] = [.brightness]
  var expanded = false

  var body: some View {
    SettingsCard {
      if sources.isEmpty {
        Text("No displays available")
          .foregroundStyle(SettingsTheme.bodyColor)
      } else {
        // Keep a small group together and center any partial last row.
        // Four displays form two pairs so no display sits on a row alone.
        let columns = sources.count == 4 ? 2 : 3
        let rows = (sources.count + columns - 1) / columns
        VStack(spacing: 10) {
          ForEach(0..<rows, id: \.self) { row in
            let start = row * columns
            let items = sources.dropFirst(start).prefix(columns)
            HStack(alignment: .top, spacing: 10) {
              ForEach(Array(items.enumerated()), id: \.element.key) { offset, source in
                let duplicate = sources.contains { $0.name == source.name && $0.key != source.key }
                let name = duplicate ? "\(source.name) (\(start + offset + 1))" : source.name
                display(source, name: name)
                  .frame(maxWidth: .infinity)
              }
            }
            .frame(maxWidth: items.count == 3 ? .infinity : (items.count == 2 ? 450 : 220))
          }
        }
        .frame(maxWidth: .infinity)
      }
    }
  }

  private func display(_ source: ProfileSource, name: String) -> some View {
    let builtIn = model.builtIn?.display.persistenceKey == source.key
    let ordinal = model.displays.firstIndex { $0.display.persistenceKey == source.key }
    let state = builtIn ? model.builtIn : ordinal.map { model.displays[$0] }
    let lighting = SettingsAccent.display(isBuiltIn: builtIn, ordinal: ordinal ?? 0)
    return ProfileDisplayTile(
      source: source, name: name, builtIn: builtIn,
      aspect: aspect(for: state, builtIn: builtIn),
      accent: state == nil ? SettingsAccent.neutral.accent : lighting.accent,
      selection: selection, choices: choices, controls: controls, expanded: expanded)
  }

  /// Arrangement has mounted dimensions even before anyone visits a display's
  /// settings. Mirrored followers can have a mode but no tile of their own.
  private func aspect(for state: AppModel.DisplayState?, builtIn: Bool) -> Double {
    if let id = state?.id {
      if let rect = model.arrangement.arrangement.tiles.first(where: { $0.id == id })?.rect,
         rect.width > 0, rect.height > 0 {
        return Double(rect.width) / Double(rect.height)
      }
      if let mode = model.displayModes.catalogs[id]?.onScreen,
         mode.logicalWidth > 0, mode.logicalHeight > 0 {
        return Double(mode.logicalWidth) / Double(mode.logicalHeight)
      }
    }
    return builtIn ? 16.0 / 10.0 : 16.0 / 9.0
  }
}

private struct ProfileDisplayTile: View {
  let source: ProfileSource
  let name: String
  let builtIn: Bool
  let aspect: Double
  let accent: Color
  let selection: Binding<Set<String>>?
  let choices: Binding<[String: Set<ProfileControl>]>?
  let controls: [ProfileControl]
  let expanded: Bool

  private var selected: Set<ProfileControl> {
    choices?.wrappedValue[source.key] ?? [.brightness]
  }

  private var canInclude: Bool {
    controls.contains { source.reading($0).available || source.reading($0).canRead }
  }

  private var note: String? {
    if selection != nil && canInclude && source.reason != nil {
      return "Brightness unavailable"
    }
    return source.reason ?? (source.visible ? nil : "Hidden in the menu bar")
  }

  var body: some View {
    let label = "\(name), \(source.level)%" + (note.map { ", \($0)" } ?? "")
    if let selection {
      let included = Binding(
        get: { selection.wrappedValue.contains(source.key) },
        set: { include in
          guard !include || canInclude else { return }
          if include { selection.wrappedValue.insert(source.key) }
          else { selection.wrappedValue.remove(source.key) }
        })
      let isIncluded = included.wrappedValue
      VStack(spacing: 6) {
        Button { included.wrappedValue.toggle() } label: {
          content(included: isIncluded)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
          Toggle("Include \(label)", isOn: included).toggleStyle(.checkbox)
        }
        .disabled(!isIncluded && !canInclude)
        .help(label)
        if isIncluded, let choices {
          if expanded {
            SettingsCardDivider()
            VStack(spacing: 0) {
              ForEach(controls, id: \.self) { control in
                option(control, choices: choices)
              }
            }
          } else if !selected.isEmpty && selected != [.brightness] {
            Text(controls.filter { selected.contains($0) }.map(\.title).joined(separator: ", "))
              .font(.caption)
              .foregroundStyle(SettingsTheme.bodyColor)
              .multilineTextAlignment(.center)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      .padding(7)
      .background(shape.fill(accent.opacity(isIncluded ? 0.07 : 0)))
      .overlay(shape.stroke(accent.opacity(isIncluded ? 0.5 : 0)))
    } else {
      content(included: nil)
        .padding(7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .help(label)
    }
  }

  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: SettingsTheme.cardRadius, style: .continuous)
  }

  private func option(_ control: ProfileControl,
                      choices: Binding<[String: Set<ProfileControl>]>) -> some View {
    let reading = source.reading(control)
    let value = reading.valueText(control)
    let enabled = reading.available || selected.contains(control)
    let label = "\(name), \(control.title), \(value)"
    let help = control == .mode ? "Save this display’s resolution and refresh rate together." : label
    let binding = Binding(
      get: { selected.contains(control) },
      set: { include in
        guard !include || reading.available else { return }
        var updated = selected
        if !include { updated.remove(control) }
        else if control == .hdr { updated = [.hdr] }
        else {
          updated.remove(.hdr)
          updated.insert(control)
        }
        choices.wrappedValue[source.key] = updated
      })
    // Settings moves a native toggle to the trailing edge and reserves
    // room for its value. Keep the same leading checklist in both editors.
    let checked = binding.wrappedValue
    return Button { binding.wrappedValue.toggle() } label: {
      HStack(alignment: .top, spacing: 6) {
        Image(systemName: checked ? "checkmark.square.fill" : "square")
          .font(.body)
          .foregroundStyle(checked ? accent : SettingsTheme.faintColor)
          .frame(width: 14, height: 23)
        VStack(alignment: .leading, spacing: 1) {
          HStack(spacing: 3) {
            Text(control.title)
              .foregroundStyle(checked ? SettingsTheme.titleColor : SettingsTheme.bodyColor)
            Spacer(minLength: 0)
            if control != .mode, reading.level != nil {
              Text(value).monospacedDigit()
            }
          }
          .frame(minHeight: 23)
          if control == .mode, reading.mode != nil {
            Text(value).font(.caption).monospacedDigit()
              .lineLimit(2)
              .minimumScaleFactor(0.9)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      .font(.callout)
      .foregroundStyle(SettingsTheme.bodyColor)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityRepresentation {
      Toggle(isOn: binding) {
        Text(label + (reading.reason.map { ", \($0)" } ?? ""))
      }
      .toggleStyle(.checkbox)
    }
    .disabled(!enabled)
    .help(reading.reason ?? help)
  }

  private func content(included: Bool?) -> some View {
    let fraction = Double(source.level) / 100
    let lit = 0.18 + 0.82 * fraction
    return VStack(spacing: 5) {
      Group {
        if builtIn {
          LaptopGlyph(aspect: aspect, accent: accent, lit: lit)
        } else {
          DisplayGlyph(aspect: aspect, accent: accent, lit: lit, showsReflection: false)
        }
      }
      .frame(height: 90)
      HStack(spacing: 5) {
        if let included {
          Image(systemName: included ? "checkmark.square.fill" : "square")
            .foregroundStyle(included ? accent : SettingsTheme.bodyColor)
        }
        Text(name)
          .fontWeight(.medium)
          .foregroundStyle(SettingsTheme.titleColor)
          .lineLimit(1)
          .truncationMode(.middle)
      }
      if !expanded || included != true {
        HStack(spacing: 6) {
          Image(systemName: "sun.max.fill")
          SettingsBrightnessBar(fraction: fraction)
            .frame(width: 68)
          Text("\(source.level)%")
            .monospacedDigit()
            .frame(minWidth: 34, alignment: .trailing)
        }
        .font(.callout)
        .foregroundStyle(SettingsTheme.bodyColor)
      }
      if let note {
        Text(note)
          .font(.caption)
          .foregroundStyle(SettingsTheme.bodyColor)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity)
    .contentShape(shape)
  }
}
