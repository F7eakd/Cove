package local.cove.network;

import android.app.*;
import android.content.Intent;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.net.VpnService;
import android.os.*;
import android.text.*;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.net.*;
import java.util.*;
import javax.net.ssl.HttpsURLConnection;
import org.json.*;
import static java.nio.charset.StandardCharsets.UTF_8;

public final class Home extends Activity {
    private static final int MINT=0xff70ead1, INK=0xff101920, CARD=0xff1c2a34, DIM=0xffa3b8c5;
    private Vault vault;
    private JSONObject state;
    private LinearLayout page;
    private TextView status, power;
    private String tab="Home", query="";
    private boolean importing;
    private final Handler timer = new Handler(Looper.getMainLooper());
    private final Runnable tick = new Runnable() {
        public void run() {
            if (status!=null) {
                long t = Tunnel.since;
                status.setText(Tunnel.status+(t==0?"":"   "+android.text.format.DateUtils.formatElapsedTime(
                    (SystemClock.elapsedRealtime()-t)/1000)));
                power.setText(Tunnel.active?"Disconnect":"Connect");
            }
            timer.postDelayed(this,500);
        }
    };
    @Override protected void onResume() { super.onResume(); tick.run(); }
    @Override protected void onPause() { timer.removeCallbacks(tick); super.onPause(); }

    @Override public void onCreate(Bundle bundle) {
        super.onCreate(bundle);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        try {
            vault = new Vault(this);
            state = vault.read();
        } catch (Exception e) {
            new AlertDialog.Builder(this).setMessage("Could not unlock Cove. Your saved library was left untouched.")
                .setCancelable(false).setPositiveButton("Close",(d,i)->finish()).show();
            return;
        }
        LinearLayout root = column();
        root.setBackgroundColor(INK);
        root.setOnApplyWindowInsetsListener((v,insets)->{
            Insets i=insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
            v.setPadding(i.left+dp(18),i.top+dp(10),i.right+dp(18),i.bottom+dp(8));
            return insets;
        });
        LinearLayout header = new LinearLayout(this);
        ImageView logo = new ImageView(this);
        logo.setImageResource(R.drawable.cove);
        header.addView(logo,dp(46),dp(46));
        header.addView(label("  Cove",28,Color.WHITE),weight());
        header.addView(button("+  Add",this::add));
        root.addView(header);
        ScrollView scroll = new ScrollView(this);
        page = column();
        scroll.addView(page);
        root.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        LinearLayout nav = new LinearLayout(this);
        for (String name : List.of("Home","Servers","Routing")) {
            nav.addView(button(name,()->{ tab=name; render(); scroll.scrollTo(0,0); }),weight());
        }
        root.addView(nav);
        setContentView(root);
        render();
        if (checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=0)
            requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS},10);
    }

    private int dp(int n) { return Math.round(n*getResources().getDisplayMetrics().density); }
    private LinearLayout.LayoutParams weight() { return new LinearLayout.LayoutParams(0,-2,1); }
    private LinearLayout column() {
        LinearLayout l = new LinearLayout(this);
        l.setOrientation(LinearLayout.VERTICAL);
        return l;
    }
    private TextView label(String s,int size,int color) {
        TextView t = new TextView(this);
        t.setText(s); t.setTextSize(size); t.setTextColor(color);
        t.setPadding(0,dp(12),0,dp(12));
        return t;
    }
    private TextView button(String s,Runnable action) {
        TextView t=label(s,16,MINT);
        t.setGravity(Gravity.CENTER); t.setMinHeight(dp(48)); t.setMinWidth(dp(58));
        t.setOnClickListener(v->action.run()); t.setFocusable(true);
        return t;
    }
    private void round(View v,int color) {
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(color); bg.setCornerRadius(dp(20)); v.setBackground(bg);
        v.setPadding(dp(16),dp(14),dp(16),dp(14));
    }
    private EditText field(String hint,String text) {
        EditText e = new EditText(this);
        e.setHint(hint); e.setText(text); e.setMaxLines(6);
        e.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        return e;
    }
    private void toast(String msg) { Toast.makeText(this,msg,Toast.LENGTH_LONG).show(); }
    private JSONArray groups() { return state.optJSONArray("groups"); }
    private JSONObject selected() {
        for (int i=0;i<groups().length();i++) {
            JSONArray nodes=groups().optJSONObject(i).optJSONArray("nodes");
            for (int j=0;j<nodes.length();j++) {
                JSONObject node=nodes.optJSONObject(j);
                if (state.optString("id").equals(node.optString("id"))) return node;
            }
        }
        return null;
    }
    private void render() {
        status=null;
        page.removeAllViews();
        page.addView(label(tab,22,Color.WHITE));
        if (tab.equals("Routing")) { routing(); return; }
        if (tab.equals("Servers")) { servers(); return; }
        LinearLayout panel=column();
        round(panel,CARD);
        status=label(Tunnel.status,18,MINT);
        status.setGravity(Gravity.CENTER);
        panel.addView(status);
        power=button(Tunnel.active?"Disconnect":"Connect",()->{
            if (Tunnel.active) stopService(new Intent(this,Tunnel.class)); else connect();
        });
        round(power,MINT); power.setTextColor(INK); power.setTextSize(21);
        panel.addView(power);
        String mode=state.optBoolean("local")?"Local proxy":"Device VPN";
        panel.addView(button(mode+"   ›",()->{tab="Routing";render();}));
        page.addView(panel);
        page.addView(label("Selected server",15,DIM));
        JSONObject n=selected();
        if (n==null) page.addView(button(groups().length()==0?"Add your first server":"Choose a server",()->{
            if (groups().length()==0) add(); else {tab="Servers";render();}
        }));
        else {
            TextView choice=button(describe(n),()->{tab="Servers";render();});
            round(choice,CARD); page.addView(choice);
        }
        if (importing) page.addView(label("Importing…",15,DIM));
    }
    private String describe(JSONObject n) {
        JSONObject out=n.optJSONObject("exit");
        return n.optString("name")+"\n"+out.optString("type").toUpperCase(Locale.ROOT)+"  ·  "+out.optString("server");
    }

    private void connect() {
        if (selected()==null) { tab="Servers"; render(); return; }
        Intent request = VpnService.prepare(this);
        if (request!=null) startActivityForResult(request,1); else start();
    }
    private void start() {
        JSONObject node=selected();
        if (node==null) return;
        JSONObject exit=node.optJSONObject("exit");
        Map<String,Object> map=new HashMap<>();
        exit.keys().forEachRemaining(k->map.put(k,exit.opt(k)));
        String config=new JSONObject(Profiles.config(map,state.optBoolean("lan"),state.optString("domains"),state.optBoolean("local"))).toString();
        startForegroundService(new Intent(this,Tunnel.class).putExtra("config",config).putExtra("excluded",state.optString("apps")));
    }
    @Override protected void onActivityResult(int code,int result,Intent data) {
        super.onActivityResult(code,result,data);
        if (result!=RESULT_OK) return;
        if (code==1) start();
        if (code==2 && data!=null && data.getData()!=null)
            load(()->read(getContentResolver().openInputStream(data.getData())),null,null);
    }

    private void routing() {
        CheckBox local=new CheckBox(this), lan=new CheckBox(this);
        local.setText("Local proxy only"); local.setChecked(state.optBoolean("local"));
        lan.setText("Bypass local networks"); lan.setChecked(state.optBoolean("lan"));
        page.addView(local);
        page.addView(label("Local mode opens HTTP and SOCKS on 127.0.0.1:18790 for any app on this device. Configure clients manually. Both modes request VPN authorization.",14,DIM));
        page.addView(lan);
        page.addView(label("Direct domains • use = for an exact match",15,DIM));
        EditText domains=field("example.com, =mail.example.org",state.optString("domains"));
        page.addView(domains);
        page.addView(label("Apps outside the VPN • package names",15,DIM));
        EditText apps=field("com.example.app",state.optString("apps"));
        page.addView(apps);
        page.addView(button("Apply",()->{
            String names=domains.getText().toString().trim();
            try {
                Profiles.config(Map.of(),false,names,false);
                state.put("domains",names).put("apps",apps.getText().toString().trim())
                    .put("local",local.isChecked()).put("lan",lan.isChecked());
                tab="Home"; save(true);
            } catch (Exception e) { toast("Check the domain list."); }
        }));
        page.addView(label("Applying changes restarts an active session. Traffic can go directly during a restart. Cove itself uses the regular network.",14,DIM));
    }

    private void save(boolean restart) {
        try { vault.save(state); }
        catch (Exception failure) { toast("Changes could not be saved."); recreate(); return; }
        render();
        if (restart && Tunnel.active) {
            if (selected()==null) stopService(new Intent(this,Tunnel.class)); else connect();
        }
    }

    private void servers() {
        EditText search=field("Search servers",query);
        search.setSingleLine();
        page.addView(search);
        LinearLayout results=column();
        page.addView(results);
        search.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s,int a,int b,int c) {}
            public void onTextChanged(CharSequence s,int a,int b,int c) {}
            public void afterTextChanged(Editable s) { query=s.toString(); list(results); }
        });
        list(results);
    }
    private void list(LinearLayout results) {
        results.removeAllViews();
        JSONObject current=selected();
        if (groups().length()==0) results.addView(button("Import servers",this::add));
        for (int i=0;i<groups().length();i++) {
            JSONObject group=groups().optJSONObject(i);
            LinearLayout row=new LinearLayout(this);
            row.addView(label(group.optString("title"),16,DIM),weight());
            String source=group.optString("source");
            if (!source.isEmpty()) row.addView(button("Refresh",()->load(()->download(source),source,group)));
            row.addView(button("Delete",()->new AlertDialog.Builder(this).setMessage("Remove this group?")
                .setNegativeButton("Cancel",null).setPositiveButton("Delete",(d,w)->{
                    int index=indexOf(group);
                    if (index>=0) groups().remove(index);
                    save(selected()==null);
                }).show()));
            results.addView(row);
            JSONArray nodes=group.optJSONArray("nodes");
            for (boolean starred : new boolean[]{true,false}) for (int j=0;j<nodes.length();j++) {
                JSONObject node=nodes.optJSONObject(j);
                if (node.optBoolean("star")!=starred || !describe(node).toLowerCase(Locale.ROOT).contains(query.toLowerCase(Locale.ROOT))) continue;
                LinearLayout item=new LinearLayout(this);
                TextView pick=button(describe(node),()->{
                    try { state.put("id",node.optString("id")); } catch (JSONException impossible) { throw new AssertionError(); }
                    tab="Home"; save(true);
                });
                pick.setGravity(Gravity.START);
                if (current!=node) pick.setTextColor(Color.WHITE);
                item.addView(pick,weight());
                item.addView(button(starred?"★":"☆",()->{
                    try { node.put("star",!starred); } catch (JSONException impossible) { throw new AssertionError(); }
                    save(false);
                }));
                results.addView(item);
            }
        }
    }
    private int indexOf(JSONObject group) {
        for (int i=0;i<groups().length();i++) if (groups().optJSONObject(i)==group) return i;
        return -1;
    }
    private void add() {
        EditText input=field("Paste links or Base64","");
        CheckBox remote=new CheckBox(this);
        remote.setText("Download HTTPS subscription");
        LinearLayout form=column();
        form.addView(input); form.addView(remote);
        AlertDialog dialog=new AlertDialog.Builder(this).setTitle("Add servers").setView(form)
            .setNeutralButton("File",(d,i)->startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"),2))
            .setNegativeButton("Cancel",null).setPositiveButton("Import",(d,i)->{
                String s=Profiles.unwrap(input.getText().toString());
                if (remote.isChecked()) load(()->download(s),s,null);
                else load(()->s,null,null);
            }).create();
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.show();
    }

    private static String read(InputStream input) throws IOException {
        try (InputStream stream=input; ByteArrayOutputStream bytes=new ByteArrayOutputStream()) {
            byte[] buf=new byte[8192];
            int n;
            while ((n=stream.read(buf))!=-1) {
                if (bytes.size()+n>Profiles.LIMIT) throw new IOException();
                bytes.write(buf,0,n);
            }
            return new String(bytes.toByteArray(),UTF_8);
        }
    }
    private static String download(String url) throws Exception {
        URL u=new URL(url);
        if (!"https".equals(u.getProtocol()) || u.getUserInfo()!=null) throw new IOException();
        HttpsURLConnection c=(HttpsURLConnection)u.openConnection();
        c.setConnectTimeout(12000); c.setReadTimeout(15000); c.setInstanceFollowRedirects(false);
        c.setRequestProperty("User-Agent","Cove/0.9 Android");
        try {
            if (c.getResponseCode()!=200) throw new IOException();
            return read(c.getInputStream());
        } finally { c.disconnect(); }
    }
    private void load(java.util.concurrent.Callable<String> input,String source,JSONObject previous) {
        if (importing) { toast("An import is already running."); return; }
        importing=true;
        toast("Importing…");
        new Thread(()->{
            try {
                Profiles.Batch batch=Profiles.parse(input.call(),json->{
                    JSONObject obj=new JSONObject(json);
                    Map<String,String> values=new HashMap<>();
                    obj.keys().forEachRemaining(k->{ if (!obj.optString(k).isEmpty()) values.put(k,obj.optString(k)); });
                    return values;
                });
                JSONObject group=new JSONObject().put("source",source)
                    .put("title",source==null?"Imported servers":new URL(source).getHost());
                JSONArray nodes=new JSONArray();
                for (Profiles.Node node : batch.nodes()) {
                    JSONObject exit=new JSONObject(node.exit());
                    String id=UUID.nameUUIDFromBytes(exit.toString().getBytes(UTF_8)).toString();
                    nodes.put(new JSONObject().put("name",node.name()).put("exit",exit).put("id",id));
                }
                group.put("nodes",nodes);
                runOnUiThread(()->{
                    importing=false;
                    if (isDestroyed() || isFinishing()) return;
                    try {
                        boolean restart=false;
                        if (previous==null) groups().put(group);
                        else {
                            int index=indexOf(previous);
                            if (index<0) return;
                            JSONArray old=previous.getJSONArray("nodes");
                            Set<String> stars=new HashSet<>();
                            for (int i=0;i<old.length();i++) {
                                JSONObject n=old.getJSONObject(i);
                                if (n.optBoolean("star")) stars.add(n.getString("id"));
                            }
                            for (int i=0;i<nodes.length();i++) {
                                JSONObject n=nodes.getJSONObject(i);
                                n.put("star",stars.contains(n.getString("id")));
                            }
                            groups().put(index,group);
                            restart=selected()==null;
                        }
                        if (selected()==null) state.put("id",nodes.getJSONObject(0).getString("id"));
                        query=""; tab="Servers"; save(restart);
                        toast(nodes.length()+" imported • "+batch.skipped()+" skipped");
                    } catch (JSONException e) { toast("Could not save group."); }
                });
            } catch (Exception e) {
                runOnUiThread(()->{ importing=false; render(); toast("Import failed. Check the URL or server format. Saved groups are unchanged."); });
            }
        },"Cove import").start();
    }
}
