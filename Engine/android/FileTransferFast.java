import android.content.AttributionSource;
import android.content.ContentValues;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;
import android.os.IBinder;
import android.os.ParcelFileDescriptor;
import android.provider.MediaStore;
import android.util.Base64;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

public final class FileTransferFast {
    public static void main(String[] args) throws Exception {
        if (args.length != 4) throw new IllegalArgumentException("Expected MIME, name, size and user");
        String mime = args[0];
        String name = new String(Base64.decode(args[1], Base64.URL_SAFE | Base64.NO_WRAP), StandardCharsets.UTF_8);
        long expected = Long.parseLong(args[2]);
        int user = Integer.parseInt(args[3]);
        if (name.isEmpty() || name.contains("/") || expected < 0) throw new IllegalArgumentException("Invalid file");
        Object am = Class.forName("android.app.ActivityManager").getDeclaredMethod("getService").invoke(null);
        Class<?> iam = Class.forName("android.app.IActivityManager");
        IBinder token = new Binder();
        Object holder = iam.getMethod("getContentProviderExternal", String.class, int.class, IBinder.class, String.class)
                .invoke(am, "media", user, token, "MirrorMan");
        if (holder == null) throw new IllegalStateException("Media provider unavailable");
        Object provider = Class.forName("android.app.ContentProviderHolder").getField("provider").get(holder);
        Class<?> api = Class.forName("android.content.IContentProvider");
        AttributionSource caller = new AttributionSource.Builder(android.os.Process.myUid()).setPackageName("com.android.shell").build();
        ContentValues values = new ContentValues();
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
        values.put(MediaStore.MediaColumns.MIME_TYPE, mime);
        values.put(MediaStore.MediaColumns.RELATIVE_PATH, "Download/MirrorMan/" + java.util.UUID.randomUUID() + "/");
        values.put(MediaStore.MediaColumns.IS_PENDING, 1);
        Uri uri = null; boolean published = false;
        try {
            uri = (Uri) api.getMethod("insert", AttributionSource.class, Uri.class, ContentValues.class, Bundle.class)
                    .invoke(provider, caller, MediaStore.Downloads.EXTERNAL_CONTENT_URI, values, Bundle.EMPTY);
            if (uri == null) throw new IllegalStateException("Could not create file");
            ParcelFileDescriptor fd = (ParcelFileDescriptor) api.getMethod("openFile", AttributionSource.class, Uri.class, String.class, Class.forName("android.os.ICancellationSignal"))
                    .invoke(provider, caller, uri, "w", null);
            if (fd == null) throw new IllegalStateException("Could not write file");
            try (InputStream in = System.in; OutputStream out = new ParcelFileDescriptor.AutoCloseOutputStream(fd)) {
                byte[] buffer = new byte[65536]; int count; long total = 0;
                while ((count = in.read(buffer)) != -1) { out.write(buffer, 0, count); total += count; }
                if (total != expected) throw new IllegalStateException("File size mismatch");
            }
            ContentValues update = new ContentValues(); update.put(MediaStore.MediaColumns.IS_PENDING, 0);
            int rows = (Integer) api.getMethod("update", AttributionSource.class, Uri.class, ContentValues.class, Bundle.class)
                    .invoke(provider, caller, uri, update, Bundle.EMPTY);
            if (rows != 1) throw new IllegalStateException("Could not publish file");
            published = true;
            System.out.println("MIRRORMAN_URI=" + uri);
        } finally {
            if (!published && uri != null) {
                try { api.getMethod("delete", AttributionSource.class, Uri.class, Bundle.class).invoke(provider, caller, uri, Bundle.EMPTY); }
                catch (Exception ignored) { }
            }
            iam.getMethod("removeContentProviderExternal", String.class, IBinder.class).invoke(am, "media", token);
        }
    }
}
