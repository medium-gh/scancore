package com.mediumdev.scancore;

import android.content.ContentResolver;
import android.content.ContentUris;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.database.Cursor;
import android.media.tv.TvContract;
import android.media.tv.TvContract.WatchNextPrograms;
import android.net.Uri;
import android.util.Log;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.HashMap;
import java.util.Map;

// The TV home screen's own "continue watching" row: what is being watched
// here, each opening scancore://continue/<series>. The app gives the whole
// list (src/app/HomeWidget.cpp) and this makes the row match it. One taken
// out of the row by hand stays out until it is watched again.
public final class TvRow {
    private TvRow() {}

    private static final class Row {
        long row;
        boolean shown;
        long at;
    }

    // [{id, title, episode, number, cover, film, next, position, duration,
    // at}]; times in milliseconds. Never on the interface's thread.
    public static void show(Context context, String json) {
        try {
            ContentResolver resolver = context.getContentResolver();
            Map<String, Row> there = new HashMap<>();
            String[] columns = {WatchNextPrograms._ID, WatchNextPrograms.COLUMN_INTERNAL_PROVIDER_ID,
                WatchNextPrograms.COLUMN_BROWSABLE, WatchNextPrograms.COLUMN_LAST_ENGAGEMENT_TIME_UTC_MILLIS};
            try (Cursor rows = resolver.query(WatchNextPrograms.CONTENT_URI, columns, null, null, null)) {
                // No such row on this TV.
                if (rows == null) return;
                while (rows.moveToNext()) {
                    Row row = new Row();
                    row.row = rows.getLong(0);
                    row.shown = rows.getInt(2) != 0;
                    row.at = rows.getLong(3);
                    there.put(String.valueOf(rows.getString(1)), row);
                }
            }
            JSONArray list = new JSONArray(json);
            for (int i = 0; i < list.length(); ++i) {
                JSONObject item = list.getJSONObject(i);
                String id = item.getString("id");
                long at = item.getLong("at");
                Row old = there.remove(id);
                if (old != null && !old.shown && at <= old.at) continue;
                ContentValues values = values(context, item, id, at);
                if (old != null && old.shown)
                    resolver.update(ContentUris.withAppendedId(WatchNextPrograms.CONTENT_URI, old.row), values, null, null);
                else {
                    if (old != null) delete(resolver, old);
                    resolver.insert(WatchNextPrograms.CONTENT_URI, values);
                }
            }
            for (Row gone : there.values()) delete(resolver, gone);
        } catch (Exception e) {
            // A TV without the row, or that keeps it to itself.
            Log.w("SCANCORE", "TV row: " + e);
        }
    }

    private static void delete(ContentResolver resolver, Row row) {
        resolver.delete(ContentUris.withAppendedId(WatchNextPrograms.CONTENT_URI, row.row), null, null);
    }

    private static ContentValues values(Context context, JSONObject item, String id, long at) {
        boolean film = item.optBoolean("film"), next = item.optBoolean("next");
        Intent open = new Intent(Intent.ACTION_VIEW, Uri.parse("scancore://continue/" + Uri.encode(id)))
            .setPackage(context.getPackageName());
        ContentValues v = new ContentValues();
        v.put(WatchNextPrograms.COLUMN_INTERNAL_PROVIDER_ID, id);
        v.put(WatchNextPrograms.COLUMN_TYPE, film ? WatchNextPrograms.TYPE_MOVIE : WatchNextPrograms.TYPE_TV_EPISODE);
        v.put(WatchNextPrograms.COLUMN_WATCH_NEXT_TYPE, next ? WatchNextPrograms.WATCH_NEXT_TYPE_NEXT : WatchNextPrograms.WATCH_NEXT_TYPE_CONTINUE);
        v.put(WatchNextPrograms.COLUMN_LAST_ENGAGEMENT_TIME_UTC_MILLIS, at);
        v.put(WatchNextPrograms.COLUMN_TITLE, item.optString("title"));
        v.put(WatchNextPrograms.COLUMN_INTENT_URI, open.toUri(Intent.URI_INTENT_SCHEME));
        v.put(WatchNextPrograms.COLUMN_BROWSABLE, 1);
        if (!film) {
            v.put(WatchNextPrograms.COLUMN_EPISODE_DISPLAY_NUMBER, item.optString("number"));
            v.put(WatchNextPrograms.COLUMN_EPISODE_TITLE, item.optString("episode"));
        }
        String cover = item.optString("cover");
        if (cover.startsWith("http")) {
            v.put(WatchNextPrograms.COLUMN_POSTER_ART_URI, cover);
            v.put(WatchNextPrograms.COLUMN_POSTER_ART_ASPECT_RATIO, WatchNextPrograms.ASPECT_RATIO_2_3);
        }
        long duration = item.optLong("duration");
        if (duration > 0) {
            v.put(WatchNextPrograms.COLUMN_DURATION_MILLIS, duration);
            v.put(WatchNextPrograms.COLUMN_LAST_PLAYBACK_POSITION_MILLIS, item.optLong("position"));
        }
        return v;
    }
}
