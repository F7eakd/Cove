package local.cove.network;

import java.util.*;
import static java.nio.charset.StandardCharsets.UTF_8;

class Checks {
    static int checks;
    static void expect(boolean v) {
        if (!v) throw new AssertionError("Check "+(checks+1));
        checks++;
    }
    static String encode(String s) { return Base64.getUrlEncoder().withoutPadding().encodeToString(s.getBytes(UTF_8)); }
    static Profiles.Batch parse(String s) {
        return Profiles.parse(s, json->{throw new IllegalArgumentException();});
    }
    static Map<String,Object> first(String s) { return parse(s).nodes().get(0).exit(); }
    static void reject(String s) {
        try { parse(s); throw new AssertionError("Unexpected import"); }
        catch (IllegalArgumentException expected) { checks++; }
    }
    public static void main(String[] args) {
        String uuid="aabbccdd-1234-4321-8765-000000000001";
        String vless="vless://"+uuid+"@example.com:443?security=reality&pbk=example&sid=ff&sni=test.example#Paris";
        Map<String,Object> exit=first(vless);
        expect(exit.get("type").equals("vless"));
        expect(((Map<?,?>)exit.get("tls")).containsKey("reality"));
        expect(parse(encode(vless+"\n"+vless+"\nbroken")).skipped()==1);
        expect(parse(vless+"\n"+vless).nodes().size()==1);
        expect(first("ss://"+encode("aes-256-gcm:p+ss")+"@example.org:443").get("password").equals("p+ss"));
        expect(first("ss://"+encode("aes-256-gcm:secret@example.com:443")).get("type").equals("shadowsocks"));
        expect(first("trojan://a%23b@[2001:db8::1]:443?type=ws&path=%2Frelay").get("server").equals("2001:db8::1"));
        expect(first("trojan://a%23b@[2001:db8::1]:443?type=ws&path=%2Frelay").get("password").equals("a#b"));
        expect(first("socks5://example.org:1080").get("type").equals("socks"));
        expect(first("https://example.org").containsKey("tls"));
        expect(first("hy2://secret@example.org").get("server_port").equals(443));
        expect(first("tuic://"+uuid+":password@example.com").get("password").equals("password"));
        expect(Profiles.parse("vmess://"+encode("{}"), ignored->Map.of("id",uuid,"add","test.example","port","443","tls","tls","net","ws")).nodes().get(0).exit().containsKey("transport"));
        expect(Profiles.unwrap("happ://add/https%3A%2F%2Fexample.org").equals("https://example.org"));
        reject("trojan://a@example.org:443?allowInsecure=1");
        reject("socks://example.org:65536");
        reject("vless://bad@example.org:443");
        reject("happ://crypt/test");
        reject("https://example.com#App%20not%20supported");
        reject("x".repeat(Profiles.LIMIT+1));
        reject(vless.replace("reality","unknown"));
        Map<String,Object> config=Profiles.config(exit,true,"=exact.example,example.org",false);
        Map<?,?> route=(Map<?,?>)config.get("route");
        expect(route.get("final").equals("exit"));
        List<?> rules=(List<?>)route.get("rules");
        expect(((Map<?,?>)rules.get(1)).get("action").equals("hijack-dns"));
        expect(((Map<?,?>)rules.get(2)).get("ip_is_private").equals(true));
        expect(((Map<?,?>)rules.get(3)).get("domain").equals(List.of("exact.example")));
        expect(((Map<?,?>)rules.get(4)).get("domain_suffix").equals(List.of("example.org")));
        expect(((List<?>)Profiles.config(exit,false,"",true).get("inbounds")).get(0).equals(
            Map.of("type","mixed","listen","127.0.0.1","listen_port",18790)));
        System.out.println(checks+" checks passed");
    }
}
