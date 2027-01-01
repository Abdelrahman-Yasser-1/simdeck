import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.os.Looper;

// A short-lived adb shell process, not an installed application. Only prints
// package identifiers and the localized labels resolved on the emulator.
public final class SimDeckLabels {
    public static void main(String[] args) throws Exception {
        Looper.prepareMainLooper();
        Class<?> thread = Class.forName("android.app.ActivityThread");
        Object instance = thread.getMethod("systemMain").invoke(null);
        Context context = (Context) thread.getMethod("getSystemContext").invoke(instance);
        PackageManager pm = context.getPackageManager();
        for (ApplicationInfo app : pm.getInstalledApplications(0)) {
            try {
                String label = pm.getApplicationLabel(app).toString()
                    .replace('\t', ' ').replace('\r', ' ').replace('\n', ' ').trim();
                if (!label.isEmpty() && !label.equals(app.packageName)) {
                    System.out.println(app.packageName + "\t" + label);
                }
            } catch (RuntimeException unavailable) {
                // A missing resource in one package must not discard all other labels.
            }
        }
    }
}
