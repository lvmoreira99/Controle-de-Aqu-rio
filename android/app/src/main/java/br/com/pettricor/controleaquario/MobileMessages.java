package br.com.pettricor.controleaquario;

import android.app.*;
import android.content.*;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.drawable.Drawable;
import android.os.Build;
import androidx.core.app.NotificationCompat;
import androidx.core.app.NotificationManagerCompat;
import com.capacitorjs.plugins.pushnotifications.MessagingService;
import com.google.firebase.messaging.RemoteMessage;
import java.util.*;

public class MobileMessages extends MessagingService {
    private Bitmap logo() {
        int size = Math.round(64 * getResources().getDisplayMetrics().density);
        Bitmap image = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888);
        Canvas canvas = new Canvas(image);
        android.graphics.Paint paint = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
        paint.setColor(0xff07131f);
        canvas.drawCircle(size/2f, size/2f, size/2f, paint);
        Drawable fish = getDrawable(R.drawable.ic_cuidados).mutate();
        fish.setTint(0xff22d3ee);
        int inset = size / 9;
        fish.setBounds(inset, inset, size - inset, size - inset);
        fish.draw(canvas);
        return image;
    }

    @Override
    public void onMessageReceived(RemoteMessage message) {
        Map<String,String> data = message.getData();
        String id = data.get("id");
        SharedPreferences prefs = getSharedPreferences("mobile",0);
        if (id == null || !prefs.getString("uid","").equals(data.get("uid"))
            || prefs.getString("uid","").isEmpty()
            || Arrays.asList(prefs.getString("muted","").split(",")).contains(data.get("category"))) return;
        Calendar clock = Calendar.getInstance(TimeZone.getTimeZone("America/Sao_Paulo"));
        int hour = clock.get(Calendar.HOUR_OF_DAY);
        long remaining;
        try { remaining = Long.parseLong(data.get("expires")) - System.currentTimeMillis(); }
        catch (NumberFormatException e) { return; }
        NotificationManagerCompat manager = NotificationManagerCompat.from(this);
        if (hour < 8 || hour >= 20 || remaining <= 0 || !manager.areNotificationsEnabled()) return;
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(new NotificationChannel("cuidados","Cuidados com o aquário",NotificationManager.IMPORTANCE_DEFAULT));
        }
        Intent intent = new Intent(this,MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        intent.putExtra("google.message_id",id);
        for (String key : new String[]{"uid","category","date","id"}) intent.putExtra(key,data.get(key));
        PendingIntent tap = PendingIntent.getActivity(this,id.hashCode(),intent,PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        Notification notification = new NotificationCompat.Builder(this,"cuidados")
            .setSmallIcon(R.drawable.ic_cuidados)
            .setColor(0xff22d3ee)
            .setLargeIcon(logo())
            .setContentTitle("Controle de Aquário".equals(data.get("title")) ? null : data.get("title"))
            .setContentText(data.get("body"))
            .setStyle(new NotificationCompat.BigTextStyle().bigText(data.get("body")))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE).setContentIntent(tap)
            .setOnlyAlertOnce(true).setAutoCancel(true).build();
        try { manager.notify(id,0,notification); } catch(SecurityException ignored) { /* Permissão revogada. */ }
    }
}
