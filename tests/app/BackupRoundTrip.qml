import QtQuick
import Scancore

Item {
    property var operation
    Component.onCompleted: {
        const args = App.startAction
        operation = args.backupMode === "export" ? App.exportBackup(args.backupUrl)
                    : App.importBackup(args.backupUrl, args.backupMode === "preview", args.backupMode === "merge", args.backupMode === "recover")
        operation.finished.connect(result => {
            const matches = args.backupMode !== "preview" ||
                (result.entries === args.expectedEntries && result.progress === args.expectedEntries)
            Qt.exit(!args.expectFailure && matches ? 0 : 1)
        })
        operation.failed.connect(error => {
            console.warn("BACKUP", error)
            Qt.exit(args.expectFailure ? 0 : 1)
        })
    }
}
