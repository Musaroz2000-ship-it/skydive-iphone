import SwiftUI
import SkydiveCore

struct HistoryView: View {
    @EnvironmentObject private var environment: AppEnvironment

    @State private var records: [TaskRecord] = []
    @State private var isLoading = false

    var body: some View {
        List {
            if records.isEmpty && !isLoading {
                Section {
                    Text(L10n.t("Задач пока нет. Запустите что-нибудь на вкладке «Агент».", "No tasks yet. Run something from the Agent tab."))
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
            }

            ForEach(records) { record in
                DisclosureGroup {
                    ForEach(record.steps) { step in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: step.status == .succeeded ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 11))
                                .foregroundStyle(step.status == .succeeded ? Palette.success : Palette.textTertiary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(step.title)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Palette.textPrimary)
                                if let summary = step.resultSummary {
                                    Text(summary)
                                        .font(.caption2)
                                        .foregroundStyle(Palette.textTertiary)
                                }
                            }
                        }
                    }
                    if !record.deliverables.isEmpty {
                        Text(record.deliverables.joined(separator: "\n"))
                            .font(.caption2.monospaced())
                            .foregroundStyle(Palette.textSecondary)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Pill(
                                text: record.status.rawValue,
                                color: record.status == .completed ? Palette.success : Palette.warning
                            )
                            Spacer()
                            Text(record.startedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 10))
                                .foregroundStyle(Palette.textTertiary)
                        }
                        Text(record.goal)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Palette.textPrimary)
                        Text(record.summary)
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(3)
                    }
                }
            }
            .onDelete { offsets in
                Task { await delete(at: offsets) }
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(L10n.t("История задач", "Task History"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L10n.t("Очистить", "Clear")) {
                    Task {
                        try? await environment.history.clear()
                        await reload()
                    }
                }
                .disabled(records.isEmpty)
            }
        }
        .task { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        isLoading = true
        records = await environment.history.all()
        isLoading = false
    }

    private func delete(at offsets: IndexSet) async {
        let ids = offsets.compactMap { records.indices.contains($0) ? records[$0].id : nil }
        for id in ids {
            try? await environment.history.delete(id: id)
        }
        await reload()
    }
}
