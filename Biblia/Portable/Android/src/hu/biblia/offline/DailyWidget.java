package hu.biblia.offline;

import android.app.PendingIntent;
import android.appwidget.*;
import android.content.*;
import android.widget.RemoteViews;
import java.time.LocalDate;

public final class DailyWidget extends AppWidgetProvider {
    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        String[] references = context.getResources().getStringArray(R.array.references);
        String[] verses = context.getResources().getStringArray(R.array.verses);
        long ordinal = LocalDate.now().toEpochDay() + 719163L;
        int index = (int)Math.floorMod(ordinal, references.length);
        RemoteViews view = new RemoteViews(context.getPackageName(), R.layout.widget);
        view.setTextViewText(R.id.reference, references[index]);
        view.setTextViewText(R.id.verse, verses[index]);
        view.setOnClickPendingIntent(R.id.card, PendingIntent.getActivity(context, 0, new Intent(context, Reader.class),
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        manager.updateAppWidget(ids, view);
    }
}
