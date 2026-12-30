package com.kuon.connect;

import android.app.*;
import android.content.*;
import android.net.VpnService;
import android.os.ParcelFileDescriptor;
import android.util.Base64;
import java.io.*;
import java.net.URI;
import java.security.KeyStore;
import java.util.Enumeration;
import org.infradead.libopenconnect.LibOpenConnect;

public final class Tunnel extends VpnService {
    static { System.loadLibrary("openconnect"); }
    static volatile boolean active;
    static volatile String message = "未连接";
    private static volatile boolean stopping;
    private static Session pending;
    private static Client current;

    private static final class Session {
        final URI url;
        final String user;
        String password;
        Session(URI url, String user, String password) {
            this.url = url;
            this.user = user;
            this.password = password;
        }
    }

    static synchronized void start(Context context, URI url, String user, String password) {
        if (active) return;
        active = true;
        stopping = false;
        message = "正在连接…";
        pending = new Session(url, user, password);
        try {
            context.startForegroundService(new Intent(context, Tunnel.class));
        } catch (RuntimeException e) {
            pending = null;
            active = false;
            message = "无法启动 VPN 服务，请检查系统权限。";
        }
    }

    static synchronized void disconnect() {
        stopping = true;
        message = "正在断开…";
        if (current != null) current.cancel();
    }

    @Override public void onRevoke() { disconnect(); }

    private void notifyState(String text) {
        message = text;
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
        }
        if (session == null) {
            if (!active) stopSelf(id);
            return START_NOT_STICKY;
        }
        notifyState("正在连接…");
        new Thread(() -> run(session, id), "Kuon VPN").start();
        return START_NOT_STICKY;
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
        @Override public int onValidatePeerCert(String reason) { return -1; }
        @Override public void onProtectSocket(int fd) { if (!protect(fd)) cancel(); }

        @Override public int onProcessAuthForm(AuthForm form) {
            int port = session.url.getPort() < 0 ? 443 : session.url.getPort();
            if (stopping || session.password == null || !session.url.getHost().equalsIgnoreCase(getDNSName())
                || port != getPort()) return OC_FORM_RESULT_ERR;
            boolean user = false, password = false;
            for (FormOpt o : form.opts) {
                if (o.type == OC_FORM_OPT_HIDDEN || (o.flags & OC_FORM_OPT_IGNORE) != 0) continue;
                if (o.type == OC_FORM_OPT_TEXT && "username".equalsIgnoreCase(o.name) && !user) {
                    o.value = session.user;
                    user = true;
                } else if (o.type == OC_FORM_OPT_PASSWORD && "password".equalsIgnoreCase(o.name) && !password) {
                    o.value = session.password;
                    password = true;
                } else return OC_FORM_RESULT_ERR;
            }
            if (!password && (!user || suppliedUser)) return OC_FORM_RESULT_ERR;
            if (password) session.password = null;
            suppliedUser |= user;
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
            if (client.setProtocol("anyconnect") != 0 || client.parseURL(session.url.toASCIIString()) != 0
                || client.obtainCookie() != 0 || stopping) return;
            int port = session.url.getPort() < 0 ? 443 : session.url.getPort();
            if (!session.url.getHost().equalsIgnoreCase(client.getDNSName()) ||
                port != client.getPort() || client.makeCSTPConnection() != 0 || stopping) return;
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
            if (stopping) return;
            notifyState("已连接");
            client.mainloop(120, 10);
        } catch (Exception ignored) {
            // Never log credentials, server forms or gateway responses.
        } finally {
            synchronized (Tunnel.class) {
                current = null;
                session.password = null;
                if (client != null) client.destroy();
                stopForeground(STOP_FOREGROUND_REMOVE);
                stopSelf(id);
                message = stopping ? "已断开" : "连接失败或已中断，请检查服务器、证书和账号。";
                active = false;
            }
        }
    }
}
