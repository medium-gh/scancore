package com.mediumdev.scancore;

import android.content.Context;
import android.content.Intent;
import android.content.UriPermission;
import java.io.FileInputStream;
import java.io.OutputStream;
import android.database.Cursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.DocumentsContract;
import android.provider.OpenableColumns;
import java.util.Locale;

// A folder chosen through the system's picker (a content:// address), read
// with one query to its documents provider. Qt's file engine asks once per
// file and attribute, which made a big Mihon downloads folder take minutes.
public final class Folders {
    private Folders() {}

    public static Intent downloadPicker(Context context) {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION | Intent.FLAG_GRANT_PREFIX_URI_PERMISSION);
        return intent.resolveActivity(context.getPackageManager()) == null ? null : intent;
    }

    public static String keepDownloadFolder(Context context, Intent result) {
        try {
            Uri tree = result.getData();
            context.getContentResolver().takePersistableUriPermission(tree,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
            return tree.toString();
        } catch (Exception ignored) { return null; }
    }

    public static boolean writable(Context context, String address) {
        Uri tree = Uri.parse(address);
        for (UriPermission grant : context.getContentResolver().getPersistedUriPermissions())
            if (tree.equals(grant.getUri()) && grant.isReadPermission() && grant.isWritePermission())
                return list(context, address) != null;
        return false;
    }

    // An empty path creates a directory. Files are copied from private staging.
    public static String create(Context context, String parent, String name, String path) {
        Uri output = null;
        try {
            Uri dir = Uri.parse(parent);
            if (!DocumentsContract.isDocumentUri(context, dir))
                dir = DocumentsContract.buildDocumentUriUsingTree(dir, DocumentsContract.getTreeDocumentId(dir));
            String mime = path.isEmpty() ? DocumentsContract.Document.MIME_TYPE_DIR :
                    android.webkit.MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substring(name.lastIndexOf('.') + 1));
            output = DocumentsContract.createDocument(context.getContentResolver(), dir,
                    mime == null ? "application/octet-stream" : mime, name);
            if (output == null) return null;
            if (!path.isEmpty()) {
                try (FileInputStream input = new FileInputStream(path);
                     OutputStream out = context.getContentResolver().openOutputStream(output, "w")) {
                    byte[] buffer = new byte[65536];
                    int count;
                    while ((count = input.read(buffer)) != -1) out.write(buffer, 0, count);
                }
            }
            return output.toString();
        } catch (Exception ignored) {
            if (output != null) remove(context, output.toString(), path.isEmpty());
            return null;
        }
    }

    // A descriptor the caller closes, or -1.
    public static int open(Context context, String address) {
        try (ParcelFileDescriptor file = context.getContentResolver().openFileDescriptor(Uri.parse(address), "r")) {
            return file == null ? -1 : file.detachFd();
        } catch (Exception ignored) {
            return -1;
        }
    }

    public static boolean remove(Context context, String address, boolean folder) {
        try {
            if (folder && !"".equals(list(context, address))) return false;
            return DocumentsContract.deleteDocument(context.getContentResolver(), Uri.parse(address));
        } catch (Exception ignored) { return false; }
    }

    // Document IDs need not contain the file name. Some providers expose
    // only the MIME type, others only a display name.
    // What the provider calls a file: its address may be no more than a number.
    // A video without an ending gets one, so it is known as a video.
    public static String name(Context context, String address) {
        final Uri uri = Uri.parse(address);
        String name = null;
        try (Cursor cursor = context.getContentResolver().query(uri, new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (cursor != null && cursor.moveToFirst())
                name = cursor.getString(0);
        } catch (Exception ignored) {}
        if (name == null || name.isEmpty())
            name = uri.getLastPathSegment();
        if (name != null && !name.matches(".*\\.[A-Za-z0-9]{2,5}$")) {
            try {
                final String type = context.getContentResolver().getType(uri);
                if (type != null && type.startsWith("video/"))
                    name += ".mp4";
            } catch (Exception ignored) {}
        }
        return name;
    }

    public static String epubName(Context context, String address) {
        final Uri uri = Uri.parse(address);
        final String name = name(context, address);
        if (name != null && name.toLowerCase(Locale.ROOT).endsWith(".epub"))
            return name;
        try {
            if ("application/epub+zip".equalsIgnoreCase(context.getContentResolver().getType(uri)))
                return (name == null ? "Book" : name) + ".epub";
        } catch (Exception ignored) {}
        return null;
    }

    // One line per entry, "name<TAB>1 for a folder, else 0<TAB>address<TAB>
    // bytes<TAB>last modified (ms)", or null when the folder cannot be read.
    public static String list(Context context, String address) {
        try {
            final Uri uri = Uri.parse(address);
            final String parent = DocumentsContract.isDocumentUri(context, uri) ? DocumentsContract.getDocumentId(uri)
                                                                                : DocumentsContract.getTreeDocumentId(uri);
            final Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(uri, parent);
            final String[] columns = {DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                                      DocumentsContract.Document.COLUMN_MIME_TYPE, DocumentsContract.Document.COLUMN_SIZE,
                                      DocumentsContract.Document.COLUMN_LAST_MODIFIED};
            final StringBuilder out = new StringBuilder();
            try (Cursor cursor = context.getContentResolver().query(children, columns, null, null, null)) {
                if (cursor == null)
                    return null;
                while (cursor.moveToNext()) {
                    String name = cursor.getString(1);
                    final String type = cursor.getString(2);
                    if ("application/epub+zip".equalsIgnoreCase(type)) {
                        if (name == null || name.isEmpty())
                            name = "Book.epub";
                        else if (!name.toLowerCase(Locale.ROOT).endsWith(".epub"))
                            name += ".epub";
                    }
                    if (name == null)
                        continue;
                    out.append(name.replace('\t', ' ').replace('\n', ' '))
                        .append('\t')
                        .append(DocumentsContract.Document.MIME_TYPE_DIR.equals(type) ? '1' : '0')
                        .append('\t')
                        .append(DocumentsContract.buildDocumentUriUsingTree(uri, cursor.getString(0)).toString())
                        .append('\t')
                        .append(cursor.isNull(3) ? -1 : cursor.getLong(3))
                        .append('\t')
                        .append(cursor.isNull(4) ? 0 : cursor.getLong(4))
                        .append('\n');
                }
            }
            return out.toString();
        } catch (Exception e) {
            return null;
        }
    }

    // A file descriptor for a content:// file that the caller owns (mpv
    // plays it as fdclose://N), or -1.
    public static int openFd(Context context, String address) {
        try {
            final ParcelFileDescriptor pfd = context.getContentResolver().openFileDescriptor(Uri.parse(address), "r");
            return pfd == null ? -1 : pfd.detachFd();
        } catch (Exception e) {
            return -1;
        }
    }
}
