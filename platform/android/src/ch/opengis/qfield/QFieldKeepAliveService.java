/**
 * QFieldKeepAliveService.java
 *
 * aosenuma: servicio en primer plano que vive en el proceso principal de la app.
 *
 * QFieldPositioningService corre en el proceso aparte ":qt". Mientras la app
 * esta en segundo plano, el proceso principal (el que escribe el recorrido en
 * el GeoPackage) queda como proceso en cache y Android lo cierra en cuanto
 * falta memoria: el recorrido se corta sin aviso. Este servicio no hace nada
 * mas que existir en el proceso principal mientras el de posicion esta activo,
 * para que Android lo trate como servicio en primer plano y no lo cierre.
 */

package ch.opengis.qfield;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.IBinder;
import android.util.Log;

public class QFieldKeepAliveService extends Service {

    private static final String CHANNEL_ID = "qfield_service_03";
    private static final int NOTIFICATION_ID = 103;

    // Quien pide la proteccion: "posicion" (el recorrido) o "selector" (la app
    // abrio el selector de archivos, la galeria o la camara del telefono; en
    // equipos de 4 GB Android cerraba la app en cuanto se abria, y lo capturado
    // en el formulario se perdia). El servicio vive mientras quede alguno.
    private static final java.util.Set<String> motivos = new java.util.HashSet<>();

    public static synchronized void retener(Context context, String motivo) {
        motivos.add(motivo);
        start(context);
    }

    public static synchronized void soltar(Context context, String motivo) {
        motivos.remove(motivo);
        if (motivos.isEmpty()) {
            stop(context);
        }
    }

    public static void start(Context context) {
        try {
            context.startForegroundService(
                new Intent(context, QFieldKeepAliveService.class));
        } catch (RuntimeException e) {
            // Android no deja arrancarlo con la app en segundo plano: el
            // servicio de posicion sigue, solo se pierde la proteccion.
            Log.v("QFieldKeepAliveService", "No se pudo iniciar: " + e);
        }
    }

    public static void stop(Context context) {
        context.stopService(new Intent(context, QFieldKeepAliveService.class));
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        NotificationManager notificationManager =
            (NotificationManager)getSystemService(NOTIFICATION_SERVICE);
        NotificationChannel channel = new NotificationChannel(
            CHANNEL_ID, "Recorrido", NotificationManager.IMPORTANCE_LOW);
        channel.setDescription("Mantiene la app abierta mientras se graba");
        channel.enableLights(false);
        channel.enableVibration(false);
        notificationManager.createNotificationChannel(channel);

        PendingIntent contentIntent = PendingIntent.getActivity(
            this, 0, new Intent(this, QFieldActivity.class),
            PendingIntent.FLAG_IMMUTABLE);
        Notification notification =
            new Notification.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.drawable.qfield_logo_vector)
                .setWhen(System.currentTimeMillis())
                .setContentTitle(getString(R.string.positioning_title))
                .setContentText("La app sigue abierta para no perder el recorrido")
                .setContentIntent(contentIntent)
                .setOngoing(true)
                .build();
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification,
                                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION);
            } else {
                startForeground(NOTIFICATION_ID, notification);
            }
        } catch (RuntimeException e) {
            Log.v("QFieldKeepAliveService", "No se pudo pasar a primer plano: " + e);
            stopSelf();
            return START_NOT_STICKY;
        }
        // Si Android cierra el proceso de todos modos, no tiene caso que lo
        // reviva vacio: el recorrido ya se corto y la app debe abrirse a mano.
        return START_NOT_STICKY;
    }

    @Override
    public void onDestroy() {
        stopForeground(true);
        super.onDestroy();
    }
}
