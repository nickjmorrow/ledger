import LedgerCore
import SharedUI
import SwiftUI

/// The Projects page: every project with its open and total issues; tapping one lists its issues.
struct ProjectsView: View {
    @Environment(LedgerModel.self) private var model
    @State private var editing: Project?
    @State private var creating = false

    var body: some View {
        List {
            ForEach(model.projects) { p in
                let c = model.projectCounts(p.id)
                Button { model.go(.project(p.id)) } label: {
                    HStack(spacing: Space.s) {
                        Circle().fill(Color.stored(p.color)).frame(width: 10, height: 10).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(p.name).textRole(.body).foregroundStyle(ThemeColor.text)
                            if !p.description.isEmpty { Text(p.description).textRole(.caption).foregroundStyle(ThemeColor.dim).lineLimit(1) }
                        }
                        Spacer()
                        if p.status != "active" { Text(p.status.capitalized).textRole(.caption).foregroundStyle(ThemeColor.dim) }
                        Text("\(c.open) open / \(c.total)").textRole(.figureSmall).foregroundStyle(ThemeColor.dim)
                    }
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
                .contextMenu { Button("Edit") { editing = p }; Button("Delete", role: .destructive) { model.deleteProject(p.id) } }
                .swipeActions { Button("Edit") { editing = p }.tint(SharedTheme.ledger.color(.info)) }
                .listRowBackground(ThemeColor.background.view)
            }
            if model.projects.isEmpty {
                EmptyState("No projects yet", systemImage: "folder", message: "Add one with + to group issues under a project.")
                    .listRowBackground(ThemeColor.background.view).listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain).listSurface()
        .toolbar { ToolbarItem { Button { creating = true } label: { Image(systemName: "plus") }.accessibilityLabel("New project") } }
        .sheet(isPresented: $creating) { ProjectEditor(project: nil) }
        .sheet(item: $editing) { ProjectEditor(project: $0) }
    }
}
