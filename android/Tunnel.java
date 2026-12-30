package com.kuon.connect;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.net.VpnService;
import android.os.ParcelFileDescriptor;
import android.os.SystemClock;
import android.util.Base64;
import java.io.File;
import java.io.IOException;
import java.io.PrintWriter;
import java.net.URI;
import java.security.KeyStore;
import java.util.Enumeration;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;
import org.infradead.libopenconnect.LibOpenConnect;
import static com.kuon.connect.ConnectionState.Phase;
import static com.kuon.connect.ConnectionState.Reason;

public final class Tunnel extends VpnService {
    static { System.loadLibrary("openconnect"); }
    private static volatile ConnectionState state = ConnectionState.idle();
    private static volatile boolean stopping;
    private static Session pending, running;
    private static Client current;
    private Session owned;
    private static final ArrayDeque<Event> journal = new ArrayDeque<>();

    static final class Event {
        final long at = System.currentTimeMillis();
        final Phase phase;
        final Reason reason;
        Event(ConnectionState snapshot) { phase = snapshot.phase; reason = snapshot.reason; }
    }
    static synchronized List<Event> events() { return new ArrayList<>(journal); }
    static synchronized void clearEvents() { journal.clear(); }
    private static synchronized void record(ConnectionState next) {
        state = next;
        if(journal.size() >= 100) journal.removeFirst();
        journal.addLast(new Event(next));
    }

    private static final class Session {
        final String server;
        final URI url;
        final String user;
        String password;
        boolean remember, submitted;
        Reason failure = Reason.NETWORK;
        Session(URI url, String user) {
            this.url = url;
            this.server = url.toASCIIString();
            this.user = user;
        }
    }

    static ConnectionState snapshot() { return state; }

    private static void publish(Session s, Phase phase, Reason reason) {
        record(new ConnectionState(phase, reason, s.server, s.user, "", 0));
    }

    static synchronized boolean begin(Context context, URI url, String user) {
        if (state.active()) return false;
        stopping = false;
        pending = new Session(url, user);
        publish(pending, Phase.CONTACT, Reason.NONE);
        try {
            context.startForegroundService(new Intent(context, Tunnel.class));
            return true;
        } catch (RuntimeException e) {
            publish(pending, Phase.ERROR, Reason.PERMISSION);
            pending = null;
            return false;
        }
    }

    static synchronized boolean submit(String password, boolean remember) {
        if (state.phase != Phase.PASSWORD || running == null || stopping ||
            password == null || password.isEmpty() || password.length() > 2048) return false;
        running.password = password;
        running.remember = remember;
        publish(running, Phase.AUTH, Reason.NONE);
        Tunnel.class.notifyAll();
        return true;
    }

    static synchronized void disconnect() {
        if (!state.active()) return;
        stopping = true;
        Session s = running != null ? running : pending;
        if (s != null) publish(s, Phase.STOPPING, Reason.NONE);
        Tunnel.class.notifyAll();
        if (current != null) current.cancel();
    }

    static synchronized void dismissError() {
        if (state.phase == Phase.ERROR) state = ConnectionState.idle();
    }

    @Override public void onRevoke() { disconnect(); }

    private void notification(String text) {
        NotificationManager nm = getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel("vpn", "VPN", NotificationManager.IMPORTANCE_LOW));
        PendingIntent open = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class),
                                                       PendingIntent.FLAG_IMMUTABLE);
        startForeground(1, new Notification.Builder(this, "vpn").setContentTitle("Kuon Connect")
            .setContentText(text).setSmallIcon(android.R.drawable.ic_lock_lock)
            .setContentIntent(open).setOngoing(true).build());
    }

    @Override public int onStartCommand(Intent intent, int flags, int id) {
        Session session;
        synchronized (Tunnel.class) {
            session = pending;
            pending = null;
            if (session != null) { running = session; owned = session; }
        }
        if (session == null) {
            if (!state.active()) stopSelf(id);
            return START_NOT_STICKY;
        }
        try {
            notification("正在连接 / Connecting");
            new Thread(() -> run(session, id), "Kuon VPN").start();
        } catch (RuntimeException e) {
            synchronized (Tunnel.class) {
                running = null;
                publish(session, Phase.ERROR, Reason.PERMISSION);
            }
            stopSelf(id);
        }
        return START_NOT_STICKY;
    }

    @Override public void onDestroy() {
        synchronized (Tunnel.class) {
            if (owned != null && owned == running) disconnect();
        }
        super.onDestroy();
    }

    private File systemRoots() throws Exception {
        KeyStore store = KeyStore.getInstance("AndroidCAStore");
        store.load(null);
        File file = new File(getCacheDir(), "roots.pem");
        try (PrintWriter out = new PrintWriter(file, "US-ASCII")) {
            Enumeration<String> names = store.aliases();
            while (names.hasMoreElements()) {
                String alias = names.nextElement();
                if (!alias.startsWith("system:")) continue;
                out.println("-----BEGIN CERTIFICATE-----");
                out.print(Base64.encodeToString(store.getCertificate(alias).getEncoded(), Base64.DEFAULT));
                out.println("-----END CERTIFICATE-----");
            }
            if (out.checkError()) throw new IOException();
        }
        return file;
    }

    private final class Client extends LibOpenConnect {
        final Session session;
        boolean suppliedUser;
        Client(Session session) { this.session = session; }
        @Override public void onProgress(int level, String text) { }
        @Override public int onValidatePeerCert(String reason) {
            session.failure = Reason.CERTIFICATE;
            return -1;
        }
        @Override public void onProtectSocket(int fd) { if (!protect(fd)) cancel(); }

        @Override public int onProcessAuthForm(AuthForm form) {
            int port = session.url.getPort() < 0 ? 443 : session.url.getPort();
            if (stopping) return OC_FORM_RESULT_CANCELLED;
            if (!session.url.getHost().equalsIgnoreCase(getDNSName()) || port != getPort()) {
                session.failure = Reason.CERTIFICATE;
                return OC_FORM_RESULT_ERR;
            }
            if (session.submitted) {
                session.failure = Reason.AUTH;
                return OC_FORM_RESULT_ERR;
            }
            FormOpt user = null, password = null;
            for (FormOpt o : form.opts) {
                if (o.type == OC_FORM_OPT_HIDDEN || (o.flags & OC_FORM_OPT_IGNORE) != 0) continue;
                if (o.type == OC_FORM_OPT_TEXT && "username".equalsIgnoreCase(o.name) && user == null)
                    user = o;
                else if (o.type == OC_FORM_OPT_PASSWORD && "password".equalsIgnoreCase(o.name) && password == null)
                    password = o;
                else {
                    session.failure = Reason.UNSUPPORTED;
                    return OC_FORM_RESULT_ERR;
                }
            }
            if (user != null) {
                if (suppliedUser && password == null) {
                    session.failure = Reason.AUTH;
                    return OC_FORM_RESULT_ERR;
                }
                user.value = session.user;
                suppliedUser = true;
            }
            if (password == null) {
                if (user != null) return OC_FORM_RESULT_OK;
                session.failure = Reason.UNSUPPORTED;
                return OC_FORM_RESULT_ERR;
            }
            synchronized (Tunnel.class) {
                if (stopping) return OC_FORM_RESULT_CANCELLED;
                publish(session, Phase.PASSWORD, Reason.NONE);
                notification("需要密码 / Password required");
                long deadline = SystemClock.elapsedRealtime() + 180000;
                while (session.password == null && !stopping) {
                    long remain = deadline - SystemClock.elapsedRealtime();
                    if (remain <= 0) { session.failure = Reason.TIMEOUT; return OC_FORM_RESULT_ERR; }
                    try { Tunnel.class.wait(remain); }
                    catch (InterruptedException e) {
                        Thread.currentThread().interrupt();
                        return OC_FORM_RESULT_CANCELLED;
                    }
                }
                if (stopping) return OC_FORM_RESULT_CANCELLED;
                session.submitted = true;
                session.failure = Reason.AUTH;
                password.value = session.password;
            }
            return OC_FORM_RESULT_OK;
        }
    }

    private void run(Session session, int id) {
        Client client = null;
        try {
            client = new Client(session);
            synchronized (Tunnel.class) {
                if (stopping) return;
                current = client;
            }
            client.setSystemTrust(false);
            client.setCAFile(systemRoots().getAbsolutePath());
            client.disableIPv6();
            client.setDPD(30);
            if (client.setProtocol("anyconnect") != 0 || client.parseURL(session.server) != 0
                || client.obtainCookie() != 0 || stopping) return;
            int port = session.url.getPort() < 0 ? 443 : session.url.getPort();
            if (!session.submitted || !session.url.getHost().equalsIgnoreCase(client.getDNSName()) ||
                port != client.getPort()) { session.failure = Reason.CERTIFICATE; return; }
            Reason storage = Reason.NONE;
            if (session.remember && !new Credentials(this).save(session.server, session.user, session.password))
                storage = Reason.STORAGE;
            session.password = null;
            synchronized (Tunnel.class) {
                if (stopping) return;
                publish(session, Phase.TUNNEL, storage);
            }
            session.failure = Reason.ROUTES;
            if (client.makeCSTPConnection() != 0 || stopping) return;
            LibOpenConnect.IPInfo info = client.getIPInfo();
            if (info == null || info.addr == null || !info.splitExcludes.isEmpty()) return;
            Builder b = new Builder().setSession("Kuon Connect").addAddress(info.addr, 32)
                .setMtu(info.MTU > 0 ? info.MTU : 1400);
            boolean routed = false;
            for (String route : info.splitIncludes) {
                if (route.contains(":")) return;
                Route cidr = new Route(route);
                b.addRoute(cidr.address, cidr.prefix);
                routed = true;
            }
            if (!routed) b.addRoute("0.0.0.0", 0);
            for (String dns : info.DNS) {
                if (dns.contains(":")) continue;
                b.addDnsServer(dns);
                if (routed) b.addRoute(dns, 32);
            }
            try (ParcelFileDescriptor tun = b.establish()) {
                if (tun == null || client.setupTunFD(tun.detachFd()) != 0) return;
            }
            client.setupDTLS(60);
            synchronized (Tunnel.class) {
                if (stopping) return;
                record(new ConnectionState(Phase.ONLINE, storage, session.server, session.user,
                                           info.addr, SystemClock.elapsedRealtime()));
            }
            notification("已连接 / Connected");
            session.failure = Reason.INTERRUPTED;
            int retry = getSharedPreferences("preferences", MODE_PRIVATE).getInt("reconnect_timeout", 120);
            client.mainloop(Math.max(30, Math.min(120, retry)), 10);
        } catch (Exception ignored) {
            // Never log credentials, server forms or gateway responses.
        } finally {
            synchronized (Tunnel.class) {
                current = null;
                session.password = null;
                if (client != null) client.destroy();
                running = null;
                stopForeground(STOP_FOREGROUND_REMOVE);
                stopSelf(id);
                record(stopping ? ConnectionState.idle() :
                    new ConnectionState(Phase.ERROR, session.failure, session.server, session.user, "", 0));
                Tunnel.class.notifyAll();
            }
        }
    }
}
