package br.com.pettricor.controleaquario;

import android.app.*;
import android.content.*;
import android.provider.Settings;
import androidx.core.app.NotificationManagerCompat;
import com.getcapacitor.*;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.google.firebase.FirebaseApp;

@CapacitorPlugin(name="MobileGate")
public class MobileGate extends Plugin {
    @PluginMethod
    public void status(PluginCall call) {
        Context c = getContext();
        JSObject response = new JSObject();
        response.put("ready", !FirebaseApp.getApps(c).isEmpty());
        response.put("allowed", NotificationManagerCompat.from(c).areNotificationsEnabled());
        call.resolve(response);
    }

    @PluginMethod
    public void bind(PluginCall call) {
        Context c = getContext();
        SharedPreferences prefs = c.getSharedPreferences("mobile", 0);
        String uid = call.getString("uid", "");
        if (!uid.equals(prefs.getString("uid", ""))) {
            NotificationManagerCompat.from(c).cancelAll();
        }
        prefs.edit().putString("uid", uid).putString("muted", call.getString("muted","")).apply();
        call.resolve();
    }

    @PluginMethod
    public void settings(PluginCall call) {
        Context c = getContext();
        Intent intent = new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE,c.getPackageName());
        getActivity().startActivity(intent);
        call.resolve();
    }
}
