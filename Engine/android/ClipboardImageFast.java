import android.content.AttributionSource;
import android.content.ClipData;
import android.content.ContentValues;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;
import android.os.IBinder;
import android.os.ParcelFileDescriptor;
import android.provider.MediaStore;
import java.io.InputStream;
import java.io.OutputStream;
import java.lang.reflect.Method;

public final class ClipboardImageFast {
    public static void main(String[] args) throws Exception {
        if (args.length != 3 || !args[0].startsWith("image/")) throw new IllegalArgumentException();
        String mime = args[0];
        int user = Integer.parseInt(args[2]);
        Class<?> amClass = Class.forName("android.app.ActivityManager");
        Object am = amClass.getDeclaredMethod("getService").invoke(null);
        Class<?> iamClass = Class.forName("android.app.IActivityManager");
        IBinder token = new Binder();
        Object holder = iamClass.getMethod("getContentProviderExternal", String.class, int.class, IBinder.class, String.class)
                .invoke(am, "media", user, token, "MirrorMan");
        if (holder == null) throw new IllegalStateException("Media provider unavailable");
        Object provider = Class.forName("android.app.ContentProviderHolder").getField("provider").get(holder);
        Class<?> providerClass = Class.forName("android.content.IContentProvider");
        AttributionSource caller = new AttributionSource.Builder(android.os.Process.myUid()).setPackageName("com.android.shell").build();
        ContentValues values = new ContentValues();
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, args[1]);
        values.put(MediaStore.MediaColumns.MIME_TYPE, mime);
        values.put(MediaStore.MediaColumns.RELATIVE_PATH, "Download/MirrorMan/");
        values.put(MediaStore.MediaColumns.IS_PENDING, 1);
        Uri uri = null;
        boolean published = false;
        try {
            uri = (Uri) providerClass.getMethod("insert", AttributionSource.class, Uri.class, ContentValues.class, Bundle.class)
                    .invoke(provider, caller, MediaStore.Downloads.EXTERNAL_CONTENT_URI, values, Bundle.EMPTY);
            if (uri == null) throw new IllegalStateException("Could not create image");
            ParcelFileDescriptor fd = (ParcelFileDescriptor) providerClass.getMethod("openFile", AttributionSource.class, Uri.class, String.class, Class.forName("android.os.ICancellationSignal"))
                    .invoke(provider, caller, uri, "w", null);
            if (fd == null) throw new IllegalStateException("Could not write image");
            try (InputStream in = System.in; OutputStream out = new ParcelFileDescriptor.AutoCloseOutputStream(fd)) {
                byte[] buffer = new byte[65536];
                int count; long total = 0;
                while ((count = in.read(buffer)) != -1) { out.write(buffer, 0, count); total += count; }
                if (total == 0) throw new IllegalStateException("Image is empty");
            }
            ContentValues update = new ContentValues();
            update.put(MediaStore.MediaColumns.IS_PENDING, 0);
            int rows = (Integer) providerClass.getMethod("update", AttributionSource.class, Uri.class, ContentValues.class, Bundle.class)
                    .invoke(provider, caller, uri, update, Bundle.EMPTY);
            if (rows != 1) throw new IllegalStateException("Could not publish image");
            published = true;
            ClipData data = new ClipData("MirrorMan image", new String[] {mime}, new ClipData.Item(uri));
            Class<?> sm = Class.forName("android.os.ServiceManager");
            Object binder = sm.getMethod("getService", String.class).invoke(null, "clipboard");
            Object remote = Class.forName("android.content.IClipboard$Stub").getMethod("asInterface", IBinder.class).invoke(null, binder);
            Class.forName("android.content.IClipboard").getMethod("setPrimaryClip", ClipData.class, String.class, String.class, int.class, int.class)
                    .invoke(remote, data, "com.android.shell", null, user, 0);
            System.out.println("clipboard image set");
        } finally {
            if (!published && uri != null) {
                try { providerClass.getMethod("delete", AttributionSource.class, Uri.class, Bundle.class).invoke(provider, caller, uri, Bundle.EMPTY); }
                catch (Exception ignored) { }
            }
            iamClass.getMethod("removeContentProviderExternal", String.class, IBinder.class).invoke(am, "media", token);
        }
    }
}
