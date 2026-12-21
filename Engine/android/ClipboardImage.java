import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.net.Uri;
import java.lang.reflect.Method;

public final class ClipboardImage {
    public static void main(String[] args) throws Exception {
        android.os.Looper.prepareMainLooper();
        Class<?> thread = Class.forName("android.app.ActivityThread");
        Method systemMain = thread.getDeclaredMethod("systemMain");
        systemMain.setAccessible(true);
        Object instance = systemMain.invoke(null);
        Method systemContext = thread.getDeclaredMethod("getSystemContext");
        systemContext.setAccessible(true);
        Context base = (Context) systemContext.invoke(instance);
        Context shell = base.createPackageContext("com.android.shell", 0);
        Uri uri = Uri.parse(args[0]);
        ClipData data = new ClipData("MirrorMan test image", new String[] {args[1]}, new ClipData.Item(uri));
        Class<?> sm = Class.forName("android.os.ServiceManager");
        Object binder = sm.getMethod("getService", String.class).invoke(null, "clipboard");
        Class<?> stub = Class.forName("android.content.IClipboard$Stub");
        Class<?> ibinder = Class.forName("android.os.IBinder");
        Object remote = stub.getMethod("asInterface", ibinder).invoke(null, binder);
        Method set = Class.forName("android.content.IClipboard").getMethod("setPrimaryClip",
            ClipData.class, String.class, String.class, int.class, int.class);
        set.invoke(remote, data, "com.android.shell", null, Integer.parseInt(args[2]), 0);
        System.out.println("clipboard image set");
    }
}
