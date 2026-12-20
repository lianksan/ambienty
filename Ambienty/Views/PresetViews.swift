import SwiftUI

/// What the name-and-icon sheet edits.
struct PresetEdit: Identifiable {
    let id = UUID()
    /// The preset to change; nil saves the current mix as a new one
    var preset: Preset?
}

/// Name and icon of a preset in one sheet: both at the top, as large as on the main screen,
/// with every icon to pick from below. Nothing is saved until the button in the corner.
struct PresetEditor: View {
    let edit: PresetEdit
    /// Used when the name is left empty, and shown as the field's placeholder
    let defaultName: String
    var onDone: (_ name: String, _ icon: String) -> Void

    @State private var name: String
    @State private var icon: String
    /// Where the cursor is in the name
    @State private var cursor: TextSelection?
    @FocusState private var isNameFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(edit: PresetEdit, defaultName: String, onDone: @escaping (_ name: String, _ icon: String) -> Void) {
        self.edit = edit
        self.defaultName = defaultName
        self.onDone = onDone
        _name = State(initialValue: edit.preset?.name ?? "")
        _icon = State(initialValue: edit.preset?.symbol ?? Preset.defaultIcon)
    }

    /// What the preset would be called if it were saved now
    private var resolvedName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? (edit.preset?.name ?? defaultName) : trimmed
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    VStack(spacing: 0) {
                        Image(systemName: icon)
                            // Same size as the name, in a box as tall as its line, as on the main screen
                            .font(MixListView.titleFont)
                            .frame(height: MixListView.iconHeight)
                            // 3.5 times the system's pace: picking through icons shouldn't lag behind the taps
                            .contentTransition(.symbolEffect(.replace, options: .speed(3.5)))
                            .accessibilityLabel("Mix icon")
                        TextField(edit.preset?.name ?? defaultName, text: $name, selection: $cursor)
                            .font(MixListView.titleFont)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.6)
                            .submitLabel(.done)
                            .focused($isNameFocused)
                            .onSubmit(finish)
                            .accessibilityLabel("Name")
                    }
                    .padding(.top, 8)

                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(Preset.iconSections, id: \.title) { section in
                            // Grouped as before, without the group's name above
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 6), spacing: 4) {
                                ForEach(section.icons, id: \.self) { icon in
                                    iconButton(icon)
                                }
                            }
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel(section.title)
                        }
                    }
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            // Scrolling down to the icons puts the keyboard away
            .scrollDismissesKeyboard(.immediately)
            .sheetTitle(edit.preset == nil ? "Save mix" : "Edit mix")
            .toolbar {
                ToolbarItem(placement: .sheetLeading) {
                    SheetCloseButton()
                }
                ToolbarItem(placement: .confirmationAction) {
                    SheetTextButton(edit.preset == nil ? "Save" : "Done", action: finish)
                }
            }
        }
        // Opens ready to type, with the cursor after the last letter of the name
        .onAppear {
            cursor = TextSelection(insertionPoint: name.endIndex)
            isNameFocused = true
        }
    }

    private func finish() {
        onDone(resolvedName, icon)
        dismiss()
    }

    private func iconButton(_ icon: String) -> some View {
        let isSelected = icon == self.icon
        return Button {
            self.icon = icon
        } label: {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(isSelected ? Color.black : .primary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(isSelected ? Color.white : Color.fillQuaternary,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Preset.iconName(icon))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The Mixes block of the iPad and Mac sidebar: the user's own mix, a divider, the saved mixes, a divider
/// and a button for a new one. A check marks what plays; picking another plays it, like the Mixes
/// menu on iPhone.
struct MixSidebar: View {
    let presets: [Preset]
    let customSounds: [Sound]
    /// 0 is the user's own mix, then the presets in order
    @Binding var selection: Int
    var onCreate: () -> Void
    var onEdit: (Preset) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Mixes")
                .font(MixListView.titleFont)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)

            row(index: 0, icon: Preset.customIcon, name: "Custom", sounds: customSounds)
            divider
            ForEach(Array(presets.enumerated()), id: \.element.id) { offset, preset in
                row(index: offset + 1, icon: preset.symbol, name: preset.name, sounds: preset.sounds.map(\.sound))
                    .contextMenu {
                        Button {
                            onEdit(preset)
                        } label: {
                            Label("Edit name and icon", systemImage: "pencil")
                        }
                    }
            }
            divider
            Button(action: onCreate) {
                Label("Create mix", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.mixSeparator)
            .frame(height: 1)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
    }

    private func row(index: Int, icon: String, name: String, sounds: [Sound]) -> some View {
        Button {
            selection = index
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                    Text(sounds.isEmpty ? "No sounds" : sounds.map(\.name).joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if selection == index {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            // A soft light behind what plays
            .background(selection == index ? Color.fillQuaternary : .clear,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
    }
}
