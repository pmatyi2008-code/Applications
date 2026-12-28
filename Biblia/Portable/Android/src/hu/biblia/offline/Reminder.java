package hu.biblia.offline;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.os.Build;
import java.util.Calendar;

public final class Reminder extends BroadcastReceiver {
    private static final String FIRE = "hu.biblia.offline.REMINDER";
    private static final int FLAGS = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;

    static void configure(Context context, int minute, String title, String body) {
        context.getSharedPreferences("reminder", 0).edit().putInt("minute", minute)
            .putString("title", title).putString("body", body).apply();
        schedule(context);
    }

    private static void schedule(Context context) {
        AlarmManager alarms = context.getSystemService(AlarmManager.class);
        PendingIntent pending = PendingIntent.getBroadcast(context, 0, new Intent(context, Reminder.class).setAction(FIRE), FLAGS);
        int minute = context.getSharedPreferences("reminder", 0).getInt("minute", -1);
        if (minute < 0 || minute > 1439) { alarms.cancel(pending); return; }
        Calendar next = Calendar.getInstance();
        next.set(Calendar.HOUR_OF_DAY, minute / 60);
        next.set(Calendar.MINUTE, minute % 60);
        next.set(Calendar.SECOND, 0);
        next.set(Calendar.MILLISECOND, 0);
        if (next.getTimeInMillis() <= System.currentTimeMillis()) next.add(Calendar.DATE, 1);
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.getTimeInMillis(), pending);
    }

    @Override public void onReceive(Context context, Intent intent) {
        SharedPreferences settings = context.getSharedPreferences("reminder", 0);
        if (FIRE.equals(intent.getAction()) && settings.getInt("minute", -1) >= 0 &&
            (Build.VERSION.SDK_INT < 33 || context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)) {
            NotificationManager notifications = context.getSystemService(NotificationManager.class);
            notifications.createNotificationChannel(new NotificationChannel("reading", "Reading reminders", NotificationManager.IMPORTANCE_DEFAULT));
            PendingIntent open = PendingIntent.getActivity(context, 0, new Intent(context, Reader.class), FLAGS);
            Notification note = new Notification.Builder(context, "reading").setSmallIcon(android.R.drawable.ic_dialog_info)
                .setContentTitle(settings.getString("title", "Daily verse")).setContentText(settings.getString("body", "Read today’s verb."))
                .setAutoCancel(true).setContentIntent(open).build();
            notifications.notify(1, note);
        }
        schedule(context);
    }
}
