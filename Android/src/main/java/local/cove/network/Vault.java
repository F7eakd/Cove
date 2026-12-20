package local.cove.network;

import android.content.Context;
import android.security.keystore.*;
import android.util.AtomicFile;
import java.io.*;
import java.security.KeyStore;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;
import org.json.*;
import static java.nio.charset.StandardCharsets.UTF_8;

final class Vault {
    private static final String KEY = "cove.profiles";
    private final AtomicFile file;
    private final SecretKey key;

    Vault(Context context) throws Exception {
        file = new AtomicFile(new File(context.getNoBackupFilesDir(),"profiles"));
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        if (!store.containsAlias(KEY)) {
            KeyGenerator gen = KeyGenerator.getInstance("AES","AndroidKeyStore");
            gen.init(new KeyGenParameterSpec.Builder(KEY,KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes("GCM").setEncryptionPaddings("NoPadding").setKeySize(256).build());
            key = gen.generateKey();
        } else key = (SecretKey)store.getKey(KEY,null);
    }

    JSONObject read() throws Exception {
        if (!file.getBaseFile().exists()) return new JSONObject().put("groups",new JSONArray());
        byte[] data = file.readFully();
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.DECRYPT_MODE,key,new GCMParameterSpec(128,data,0,12));
        return new JSONObject(new String(c.doFinal(data,12,data.length-12),UTF_8));
    }

    void save(JSONObject state) throws Exception {
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.ENCRYPT_MODE,key);
        byte[] payload = c.doFinal(state.toString().getBytes(UTF_8));
        FileOutputStream out = file.startWrite();
        try {
            out.write(c.getIV());
            out.write(payload);
            file.finishWrite(out);
        } catch (Exception e) {
            file.failWrite(out);
            throw e;
        }
    }
}
