package local.cove.network;

import android.app.*;
import android.content.Intent;
import android.net.*;
import android.os.*;
import io.nekohasekai.libbox.*;
import java.util.concurrent.*;
import java.util.*;
import io.nekohasekai.libbox.NetworkInterface;

public final class Tunnel extends VpnService implements PlatformInterface {
    static final String STOP = "local.cove.network.STOP";
    static volatile String status = "Disconnected";
    static volatile long since;
    static volatile boolean active;
    private static final ExecutorService worker = Executors.newSingleThreadExecutor();
    private BoxService box;
    private ParcelFileDescriptor tun;
    private String excluded;
    private static boolean initialized;
    private ConnectivityManager.NetworkCallback monitor;

    private void foreground(String title) {
        NotificationManager nm = getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel("vpn","Connection",NotificationManager.IMPORTANCE_LOW));
        PendingIntent open = PendingIntent.getActivity(this,0,new Intent(this,Home.class),PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop = PendingIntent.getService(this,1,new Intent(this,Tunnel.class).setAction(STOP),PendingIntent.FLAG_IMMUTABLE);
        startForeground(1,new android.app.Notification.Builder(this,"vpn")
            .setSmallIcon(R.drawable.shield).setContentTitle(title).setContentIntent(open)
            .setOngoing(true).addAction(new android.app.Notification.Action.Builder(
                (android.graphics.drawable.Icon)null,"Disconnect",stop).build()).build());
    }

    @Override public int onStartCommand(Intent intent,int flags,int id) {
        if (intent==null || STOP.equals(intent.getAction())) {
            stopSelf();
            return START_NOT_STICKY;
        }
        foreground("Starting Cove");
        active = true;
        status = "Connecting…";
        worker.execute(() -> {
            closeSession();
            try {
                if (!initialized) {
                    SetupOptions setup = new SetupOptions();
                    setup.setBasePath(getFilesDir().getAbsolutePath());
                    setup.setWorkingPath(getFilesDir().getAbsolutePath());
                    setup.setTempPath(getCacheDir().getAbsolutePath());
                    setup.setFixAndroidStack(true);
                    Libbox.setup(setup);
                    initialized = true;
                }
                excluded = intent.getStringExtra("excluded");
                box = Libbox.newService(intent.getStringExtra("config"),this);
                box.start();
                since = SystemClock.elapsedRealtime();
                status = tun==null ? "Proxy • 127.0.0.1:18790" : "VPN running";
                new Handler(getMainLooper()).post(() -> {
                    if (active && box!=null) foreground(status);
                });
            } catch (Exception | LinkageError failure) {
                closeSession();
                status = "Startup failed • check profile and VPN access";
                stopSelf(id);
            }
        });
        return START_NOT_STICKY;
    }

    private void closeSession() {
        since = 0;
        if (box!=null) try { box.close(); } catch (Exception ignored) {}
        box = null;
        if (tun!=null) try { tun.close(); } catch (Exception ignored) {}
        tun = null;
        closeDefaultInterfaceMonitor(null);
    }
    @Override public void onRevoke() { stopSelf(); }
    @Override public void onDestroy() {
        active = false;
        worker.execute(() -> {
            closeSession();
            if (!active && !status.startsWith("Startup failed")) status = "Disconnected";
        });
        super.onDestroy();
    }

    @Override public int openTun(TunOptions options) throws Exception {
        Builder builder = new Builder().setSession("Cove").setMtu(1500).setMetered(false)
            .addAddress("172.19.0.1",30).addAddress("fdfe:dcba:9876::1",126)
            .addRoute("0.0.0.0",0).addRoute("::",0).addDnsServer("172.19.0.2")
            .addDisallowedApplication(getPackageName());
        for (String pkg : excluded.split("[,\\s]+"))
            if (!pkg.isEmpty() && !pkg.equals(getPackageName())) builder.addDisallowedApplication(pkg);
        tun = builder.establish();
        if (tun==null) throw new IllegalStateException();
        return tun.getFd();
    }

    @Override public boolean usePlatformAutoDetectInterfaceControl() { return true; }
    @Override public void autoDetectInterfaceControl(int fd) throws Exception {
        if (!protect(fd)) throw new IllegalStateException();
    }

    @Override public synchronized void startDefaultInterfaceMonitor(InterfaceUpdateListener listener) {
        ConnectivityManager cm = getSystemService(ConnectivityManager.class);
        monitor = new ConnectivityManager.NetworkCallback() {
            @Override public void onLinkPropertiesChanged(Network n, LinkProperties lp) {
                String name = lp.getInterfaceName();
                if (name==null) return;
                try {
                    java.net.NetworkInterface iface = java.net.NetworkInterface.getByName(name);
                    if (iface!=null) listener.updateDefaultInterface(name,iface.getIndex(),cm.isActiveNetworkMetered(),false);
                } catch (java.net.SocketException ignored) {}
            }
            @Override public void onLost(Network n) { listener.updateDefaultInterface("",-1,false,false); }
        };
        cm.registerDefaultNetworkCallback(monitor);
    }
    @Override public synchronized void closeDefaultInterfaceMonitor(InterfaceUpdateListener listener) {
        if (monitor!=null) {
            try { getSystemService(ConnectivityManager.class).unregisterNetworkCallback(monitor); }
            catch (IllegalArgumentException ignored) {}
            monitor = null;
        }
    }
    private static StringIterator strings(List<String> values) {
        Iterator<String> items = values.iterator();
        return new StringIterator() {
            public int len() { return values.size(); }
            public boolean hasNext() { return items.hasNext(); }
            public String next() { return items.next(); }
        };
    }

    @Override public NetworkInterfaceIterator getInterfaces() {
        ConnectivityManager cm = getSystemService(ConnectivityManager.class);
        List<NetworkInterface> all = new ArrayList<>();
        for (Network network : cm.getAllNetworks()) {
            LinkProperties props = cm.getLinkProperties(network);
            NetworkCapabilities caps = cm.getNetworkCapabilities(network);
            if (props==null || caps==null || props.getInterfaceName()==null ||
                !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) continue;
            try {
                java.net.NetworkInterface iface = java.net.NetworkInterface.getByName(props.getInterfaceName());
                if (iface==null) continue;
                NetworkInterface info = new NetworkInterface();
                info.setName(iface.getName());
                info.setIndex(iface.getIndex());
                info.setMTU(iface.getMTU());
                info.setFlags(iface.isUp() ? 65 : 0);
                info.setMetered(!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED));
                info.setType(caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ? Libbox.InterfaceTypeWIFI :
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ? Libbox.InterfaceTypeCellular :
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ? Libbox.InterfaceTypeEthernet : Libbox.InterfaceTypeOther);
                List<String> addresses = new ArrayList<>(), dns = new ArrayList<>();
                for (LinkAddress address : props.getLinkAddresses())
                    addresses.add(address.getAddress().getHostAddress().split("%")[0]+"/"+address.getPrefixLength());
                for (java.net.InetAddress address : props.getDnsServers()) dns.add(address.getHostAddress());
                info.setAddresses(strings(addresses));
                info.setDNSServer(strings(dns));
                all.add(info);
            } catch (java.net.SocketException ignored) { /* Network disappeared during enumeration. */ }
        }
        Iterator<NetworkInterface> interfaces = all.iterator();
        return new NetworkInterfaceIterator() {
            public boolean hasNext() { return interfaces.hasNext(); }
            public NetworkInterface next() { return interfaces.next(); }
        };
    }
    // Per-app routing is handled by VpnService.Builder, without querying process ownership.
    public boolean useProcFS() { return false; }
    public int findConnectionOwner(int proto,String src,int sp,String dest,int dp) { return -1; }
    public String packageNameByUid(int uid) { return ""; }
    public int uidByPackageName(String pkg) { return -1; }
    public boolean underNetworkExtension() { return false; }
    public boolean includeAllNetworks() { return false; }
    public WIFIState readWIFIState() { return null; }
    public void clearDNSCache() {}
    public void sendNotification(io.nekohasekai.libbox.Notification notification) {}
    public void writeLog(String message) {}
}
