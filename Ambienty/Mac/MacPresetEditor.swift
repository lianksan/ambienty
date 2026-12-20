#if os(macOS)
import SwiftUI

/// Name and icon of a mix, in the Mac window: a preview card with both at the top, as large as on
/// the main screen, and every icon to pick from below. Nothing is saved until Done.
struct MacPresetEditor: View {
    let edit: PresetEdit
    /// Used when the name is left empty, and shown as the field's placeholder
    let defaultName: String
    var onDone: (_ name: String, _ icon: String) -> Void
    var close: () -> Void

    @State private var name: String
    @State private var icon: String
    @State private var cursor: TextSelection?
    @FocusState private var isNameFocused: Bool

    init(edit: PresetEdit, defaultName: String,
         onDone: @escaping (_ name: String, _ icon: String) -> Void, close: @escaping () -> Void) {
        self.edit = edit
        self.defaultName = defaultName
        self.onDone = onDone
        self.close = close
        _name = State(initialValue: edit.preset?.name ?? "")
        _icon = State(initialValue: edit.preset?.symbol ?? Preset.defaultIcon)
    }

    private var resolvedName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? (edit.preset?.name ?? defaultName) : trimmed
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: 16) {
                    preview
                    VStack(spacing: 14) {
                        ForEach(Preset.iconSections, id: \.title) { section in
                            iconGrid(section)
                        }
                    }
                    .padding(12)
                    .background(Color.fillQuaternary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        // Opens ready to type, with the cursor after the last letter of the name
        .onAppear {
            cursor = TextSelection(insertionPoint: name.endIndex)
            isNameFocused = true
        }
    }

    // MARK: - Parts

    private var header: some View {
        ZStack {
            Text(edit.preset == nil ? "Save mix" : "Edit mix")
                .font(.title3.weight(.semibold))
            HStack {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .frame(width: 40, height: 40)
                        .glass(in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close")
                Spacer()
                Button(edit.preset == nil ? "Save" : "Done", action: finish)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .tint(.white)
                    .foregroundStyle(.black)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 14)
    }

    private var preview: some View {
        VStack(spacing: 0) {
            Image(systemName: icon)
                .font(MixListView.titleFont)
                .frame(height: MixListView.iconHeight)
                // Picking through icons shouldn't lag behind the clicks
                .contentTransition(.symbolEffect(.replace, options: .speed(3.5)))
                .accessibilityLabel("Mix icon")
            TextField(edit.preset?.name ?? defaultName, text: $name, selection: $cursor)
                .textFieldStyle(.plain)
                .font(MixListView.titleFont)
                .multilineTextAlignment(.center)
                .focused($isNameFocused)
                .onSubmit(finish)
                .accessibilityLabel("Name")
        }
        .foregroundStyle(.primary)
        .padding(.vertical, 20)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(Color.fillQuaternary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func iconGrid(_ section: (title: String, icons: [String])) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
            ForEach(section.icons, id: \.self) { icon in
                iconButton(icon)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(section.title)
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
                .frame(height: 40)
                .background(isSelected ? Color.white : Color.clear,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Preset.iconName(icon))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func finish() {
        onDone(resolvedName, icon)
        close()
    }
}
#endif
