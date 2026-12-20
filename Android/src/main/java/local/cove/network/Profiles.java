package local.cove.network;

import java.net.*;
import java.util.*;
import static java.nio.charset.StandardCharsets.UTF_8;
import static java.util.Map.of;

final class Profiles {
    static final int LIMIT = 8 * 1024 * 1024;
    interface JsonReader { Map<String,String> read(String json) throws Exception; }
    record Node(String name, Map<String,Object> exit) {}
    record Batch(List<Node> nodes, int skipped) {}

    static String decode(String s) {
        return URLDecoder.decode(s.replace("+","%2B"), UTF_8);
    }

    static String base64(String s) {
        return new String(Base64.getDecoder().decode(s.replace('-','+').replace('_','/')), UTF_8);
    }

    static String unwrap(String raw) {
        String s = raw.trim().replace("\uFEFF","");
        for (String p : List.of("happ://add/", "happ://import/", "happ://add?url=", "happ://import?url="))
            if (s.startsWith(p)) {
                s = s.substring(p.length());
                return s.contains("://") ? s : decode(s);
            }
        return s;
    }

    static Batch parse(String raw, JsonReader json) {
        String s = unwrap(raw);
        if (s.getBytes(UTF_8).length > LIMIT) throw new IllegalArgumentException();
        if (!s.contains("://")) s = base64(s.replaceAll("\\s",""));
        Map<Map<String,Object>,Node> unique = new LinkedHashMap<>();
        int skipped = 0;
        for (String line : s.split("\n")) {
            line = line.trim();
            if (line.isEmpty() || line.startsWith("#")) continue;
            try {
                Node node = link(line,json);
                unique.putIfAbsent(node.exit,node);
            } catch (Exception invalid) { skipped++; }
        }
        if (unique.isEmpty()) throw new IllegalArgumentException();
        return new Batch(new ArrayList<>(unique.values()),skipped);
    }

    static void require(boolean valid) {
        if (!valid) throw new IllegalArgumentException();
    }

    static Node link(String raw, JsonReader json) throws Exception {
        Map<String,String> q = new HashMap<>();
        String body = raw.split("#",2)[0];
        if (body.startsWith("vmess://") && !body.contains("@")) {
            q.putAll(json.read(base64(body.substring(8))));
            String address = q.get("add");
            if (address.contains(":") && !address.startsWith("[")) address = "["+address+"]";
            raw = "vmess://"+q.get("id")+"@"+address+":"+q.get("port");
        } else if (body.startsWith("ss://") && !body.contains("@")) {
            raw = "ss://"+base64(body.substring(5))+raw.substring(body.length());
        }
        URI u = URI.create(raw);
        String host = u.getHost().replace("[","").replace("]","");
        String kind = switch (u.getScheme()) {
            case "ss" -> "shadowsocks";
            case "socks5", "socks5h", "socks4" -> "socks";
            case "hy2" -> "hysteria2";
            case "https" -> "http";
            default -> u.getScheme();
        };
        int port = u.getPort();
        if (port == -1 && List.of("https","hy2","hysteria2","tuic").contains(u.getScheme())) port = 443;
        require(port > 0 && port <= 65535);
        if (u.getRawQuery()!=null) for (String pair : u.getRawQuery().split("&")) {
            String[] kv = pair.split("=",2);
            if (kv.length==2 && !kv[1].isEmpty()) q.put(decode(kv[0]),decode(kv[1]));
        }
        for (String key : List.of("allowInsecure","insecure","allow_insecure"))
            require(List.of("0","false").contains(q.getOrDefault(key,"0")));
        String auth = Objects.toString(u.getUserInfo(),"");
        if ((kind.equals("shadowsocks") || kind.equals("socks")) && !auth.contains(":")) {
            try {
                String clear = base64(auth);
                if (clear.contains(":")) auth = clear;
            } catch (IllegalArgumentException ignored) {}
        }
        String[] parts = auth.split(":",2);
        String user = parts[0], pass = parts.length==2 ? parts[1] : "";
        Map<String,Object> out = new LinkedHashMap<>(of("tag","exit","type",kind,"server",host,"server_port",port));
        boolean tls = u.getScheme().equals("https");
        switch (kind) {
            case "http", "socks" -> {
                if (!user.isEmpty()) { out.put("username",user); out.put("password",pass); }
                if (u.getScheme().equals("socks4")) out.put("version","4");
            }
            case "shadowsocks" -> {
                require(!user.isEmpty() && !pass.isEmpty() && !q.containsKey("plugin"));
                out.put("method",user);
                out.put("password",pass);
            }
            case "tuic" -> {
                out.put("uuid",UUID.fromString(user).toString());
                require(!pass.isEmpty());
                out.put("password",pass);
                out.put("congestion_control",q.getOrDefault("congestion_control","cubic"));
                tls = true;
            }
            case "hysteria2" -> {
                require(!auth.isEmpty());
                out.put("password",auth);
                if (q.containsKey("obfs"))
                    out.put("obfs",of("type",q.get("obfs"),"password",q.get("obfs-password")));
                tls = true;
            }
            case "trojan", "vless", "vmess" -> {
                if (kind.equals("trojan")) {
                    require(!auth.isEmpty());
                    out.put("password",auth);
                } else {
                    out.put("uuid",UUID.fromString(user).toString());
                    if (kind.equals("vless")) {
                        require(q.getOrDefault("encryption","none").equals("none"));
                        if (q.containsKey("flow")) out.put("flow",q.get("flow"));
                    } else {
                        out.put("security",q.getOrDefault("scy","auto"));
                        out.put("alter_id",Integer.parseInt(q.getOrDefault("aid","0")));
                    }
                }
                String sec = q.getOrDefault("security",q.getOrDefault("tls",kind.equals("trojan")?"tls":"none"));
                require(List.of("none","","tls","reality").contains(sec));
                tls = sec.equals("tls") || sec.equals("reality");
                String path = q.getOrDefault("path","/");
                switch (q.getOrDefault("net",q.getOrDefault("type","tcp"))) {
                    case "tcp","raw" -> require(q.getOrDefault("headerType","none").equals("none"));
                    case "ws" -> out.put("transport",of("type","ws","path",path,
                        "headers",of("Host",q.getOrDefault("host",q.getOrDefault("sni",host)))));
                    case "grpc" -> out.put("transport",of("type","grpc","service_name",q.getOrDefault("serviceName",q.getOrDefault("path",""))));
                    case "httpupgrade" -> out.put("transport",of("type","httpupgrade","path",path,"host",q.getOrDefault("host",host)));
                    default -> throw new IllegalArgumentException();
                }
            }
            default -> throw new IllegalArgumentException();
        }
        if (tls) {
            String sni = q.getOrDefault("sni",q.getOrDefault("peer",q.getOrDefault("host",host)));
            Map<String,Object> options = new HashMap<>(of("enabled",true,"server_name",sni));
            if (q.containsKey("alpn")) options.put("alpn",Arrays.asList(q.get("alpn").split(",")));
            boolean reality = "reality".equals(q.get("security"));
            if (reality || q.containsKey("fp"))
                options.put("utls",of("enabled",true,"fingerprint",q.getOrDefault("fp","chrome")));
            if (reality) options.put("reality",of("enabled",true,"public_key",q.get("pbk"),"short_id",q.getOrDefault("sid","")));
            out.put("tls",options);
        }
        String name = q.getOrDefault("ps",u.getFragment());
        if (name==null || name.isBlank()) name = host;
        require(!name.toLowerCase(Locale.ROOT).matches(".*(unsupported app|app (is )?not supported|приложение не поддерживается).*"));
        return new Node(name.substring(0,Math.min(150,name.length())),out);
    }

    static Map<String,Object> config(Map<String,Object> exit, boolean lan, String bypass, boolean local) {
        List<Object> rules = new ArrayList<>();
        rules.add(of("action","sniff"));
        rules.add(of("port",53,"action","hijack-dns"));
        if (lan) rules.add(of("ip_is_private",true,"outbound","direct"));
        List<String> exact = new ArrayList<>(), suffix = new ArrayList<>();
        for (String domain : bypass.split("[,\\s]+")) {
            if (domain.isEmpty()) continue;
            boolean single = domain.startsWith("=");
            String d = IDN.toASCII(single ? domain.substring(1) : domain, IDN.USE_STD3_ASCII_RULES);
            require(!d.isEmpty());
            (single ? exact : suffix).add(d);
        }
        if (!exact.isEmpty()) rules.add(of("domain",exact,"outbound","direct"));
        if (!suffix.isEmpty()) rules.add(of("domain_suffix",suffix,"outbound","direct"));
        Object inbound = local ? of("type","mixed","listen","127.0.0.1","listen_port",18790)
            : of("type","tun","stack","gvisor","mtu",1500,"address",List.of("172.19.0.1/30","fdfe:dcba:9876::1/126"));
        return of("log",of("disabled",true),"inbounds",List.of(inbound),
            "outbounds",List.of(exit,of("type","direct","tag","direct")),
            "dns",of("servers",List.of(of("tag","secure","address","https://1.1.1.1/dns-query","detour","exit"),
                of("tag","bootstrap","address","local","detour","direct")),
                "rules",List.of(of("outbound","any","server","bootstrap")),"final","secure"),
            "route",of("rules",rules,"final","exit"));
    }
}
