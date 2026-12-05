/**
 * QFieldLatido.java
 *
 * aosenuma: aviso de que el telefono cerro la app.
 *
 * En telefonos con poca memoria el sistema cierra la app con la pantalla
 * apagada (visto en un ZTE de 4 GB a los 36 minutos): el recorrido se corta y
 * lo capturado no sube hasta que alguien la abre, y nadie se entera.
 *
 * Mientras la actividad vive hay una alarma pendiente. Cuando vence, este
 * receptor corre en el proceso principal: si la actividad sigue viva solo
 * programa la siguiente; si el proceso es nuevo (Android lo levanto para
 * entregar la alarma) es que la app fue cerrada, y entonces avisa con sonido
 * para que alguien la toque. Al reabrir, la app entra al ultimo proyecto y
 * recupera las posiciones que guardo el servicio de posicion.
 *
 * Cerrar la app a proposito cancela la alarma: no avisa.
 */

package ch.opengis.qfield;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.SystemClock;
import android.util.Log;

public class QFieldLatido extends BroadcastReceiver {

    private static final String TAG = "QFieldLatido";
    private static final String CHANNEL_ID = "qfield_service_04";
    private static final int NOTIFICATION_ID = 104;
    private static final long CADA_MS = 5 * 60 * 1000;

    /** Verdadero solo en un proceso donde la actividad se creo y no se ha destruido. */
    private static volatile boolean actividadViva = false;

    private static PendingIntent pendiente(Context context) {
        return PendingIntent.getBroadcast(
            context, 0, new Intent(context, QFieldLatido.class),
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    private static void programar(Context context) {
        try {
            AlarmManager alarmas =
                (AlarmManager)context.getSystemService(Context.ALARM_SERVICE);
            alarmas.setAndAllowWhileIdle(
                AlarmManager.ELAPSED_REALTIME_WAKEUP,
                SystemClock.elapsedRealtime() + CADA_MS, pendiente(context));
        } catch (RuntimeException e) {
            Log.w(TAG, "No se pudo programar el latido: " + e);
        }
    }

    /** La actividad arranco: quita un aviso viejo y empieza a latir. */
    public static void alArrancar(Context context) {
        actividadViva = true;
        try {
            ((NotificationManager)context.getSystemService(
                 Context.NOTIFICATION_SERVICE))
                .cancel(NOTIFICATION_ID);
        } catch (RuntimeException e) {
            Log.w(TAG, "No se pudo quitar el aviso: " + e);
        }
        programar(context.getApplicationContext());
    }

    /** La actividad se cerro a proposito: sin latido no hay aviso. */
    public static void alCerrar(Context context) {
        actividadViva = false;
        try {
            ((AlarmManager)context.getSystemService(Context.ALARM_SERVICE))
                .cancel(pendiente(context.getApplicationContext()));
        } catch (RuntimeException e) {
            Log.w(TAG, "No se pudo cancelar el latido: " + e);
        }
    }

    @Override
    public void onReceive(Context context, Intent intent) {
        if (actividadViva) {
            programar(context.getApplicationContext());
            return;
        }
        Log.w(TAG, "La app fue cerrada por el sistema: se avisa");
        try {
            NotificationManager notificaciones =
                (NotificationManager)context.getSystemService(
                    Context.NOTIFICATION_SERVICE);
            NotificationChannel canal = new NotificationChannel(
                CHANNEL_ID, "La app se cerró",
                NotificationManager.IMPORTANCE_HIGH);
            canal.setDescription(
                "Avisa cuando el teléfono cierra la app durante la jornada");
            canal.enableVibration(true);
            notificaciones.createNotificationChannel(canal);

            PendingIntent abrir = PendingIntent.getActivity(
                context, 0, new Intent(context, QFieldActivity.class),
                PendingIntent.FLAG_IMMUTABLE);
            Notification aviso =
                new Notification.Builder(context, CHANNEL_ID)
                    .setSmallIcon(R.drawable.qfield_logo_vector)
                    .setWhen(System.currentTimeMillis())
                    .setContentTitle("El teléfono cerró la app")
                    .setContentText(
                        "Toca aquí para abrirla: el recorrido y la subida están detenidos.")
                    .setStyle(new Notification.BigTextStyle().bigText(
                        "Toca aquí para abrirla: el recorrido y la subida están detenidos."))
                    .setContentIntent(abrir)
                    .setAutoCancel(true)
                    .setCategory(Notification.CATEGORY_ALARM)
                    .build();
            notificaciones.notify(NOTIFICATION_ID, aviso);
        } catch (RuntimeException e) {
            Log.w(TAG, "No se pudo avisar: " + e);
        }
    }
}
