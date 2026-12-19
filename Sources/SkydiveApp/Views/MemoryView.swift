import SwiftUI
import SkydiveCore

struct MemoryView: View {
    @EnvironmentObject private var environment: AppEnvironment

    @State private var records: [MemoryRecord] = []
    @State private var newMemory = ""
    @State private var isLoading = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 8) {
                    TextField(L10n.t("Добавить факт или предпочтение", "Add a durable fact or preference"), text: $newMemory, axis: .vertical)
                        .lineLimit(1...3)
                    Button {
                        addMemory()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Palette.accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(newMemory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } footer: {
                Text(L10n.t("Память хранится в JSON в папке Documents приложения и очищается от ключей, карт и адресов почты. Поиск лексический и полностью на устройстве.", "Memory is stored as JSON in the app's Documents folder, sanitised for keys, cards and emails. Retrieval is lexical and fully on-device."))
            }

            Section(L10n.t("Сохранённая память", "Stored memories")) {
                if records.isEmpty && !isLoading {
                    Text(L10n.t("Пока пусто. Завершённые задачи добавляют краткий итог автоматически.", "Nothing stored yet. Finished tasks add a short summary automatically."))
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                ForEach(records) { record in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Pill(text: record.kind.rawValue, color: Palette.accentSecondary)
                            Spacer()
                            Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 10))
                                .foregroundStyle(Palette.textTertiary)
                        }
                        Text(record.text)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.textPrimary)
                    }
                    .padding(.vertical, 2)
                }
                .onDelete { offsets in
                    Task { await delete(at: offsets) }
                }
            }

            Section {
                Button(L10n.t("Очистить всю память", "Clear all memory")) {
                    Task {
                        try? await environment.memory.clear()
                        await reload()
                    }
                }
                .foregroundStyle(Palette.danger)
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(L10n.t("Память", "Memory"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        isLoading = true
        records = await environment.memory.all()
        isLoading = false
    }

    private func addMemory() {
        let text = newMemory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        newMemory = ""
        Task {
            _ = try? await environment.memory.add(text: text, kind: .fact, tags: ["manual"], importance: 0.7)
            await reload()
        }
    }

    private func delete(at offsets: IndexSet) async {
        let ids = offsets.compactMap { records.indices.contains($0) ? records[$0].id : nil }
        for id in ids {
            try? await environment.memory.delete(id: id)
        }
        await reload()
    }
}
