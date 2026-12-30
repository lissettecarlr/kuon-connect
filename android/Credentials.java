package com.kuon.connect;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** Optional, device-bound credential storage. No password leaves the app in an Intent or Bundle. */
final class Credentials {
    private static final String ALIAS = "Kuon.Connect.Passwords.v1";
    private final SharedPreferences store;

    Credentials(Context context) {
        store = context.getSharedPreferences("credentials", Context.MODE_PRIVATE);
    }

    private static String key(String server, String user) throws Exception {
        MessageDigest sha = MessageDigest.getInstance("SHA-256");
        sha.update(server.getBytes(StandardCharsets.UTF_8));
        sha.update((byte) 0);
        return Base64.encodeToString(sha.digest(user.getBytes(StandardCharsets.UTF_8)),
                                     Base64.NO_WRAP);
    }

    private static SecretKey secretKey() throws Exception {
        KeyStore keys = KeyStore.getInstance("AndroidKeyStore");
        keys.load(null);
        if (keys.containsAlias(ALIAS)) return (SecretKey) keys.getKey(ALIAS, null);
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,
                                                           "AndroidKeyStore");
        generator.init(new KeyGenParameterSpec.Builder(ALIAS,
                KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build());
        return generator.generateKey();
    }

    boolean contains(String server, String user) {
        try { return store.contains(key(server, user)); }
        catch (Exception e) { return false; }
    }

    synchronized boolean forget(String server, String user) {
        try { return store.edit().remove(key(server, user)).commit(); }
        catch (Exception e) { return false; }
    }

    synchronized boolean save(String server, String user, String password) {
        byte[] bytes = password.getBytes(StandardCharsets.UTF_8);
        try {
            String name = key(server, user);
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.ENCRYPT_MODE, secretKey());
            cipher.updateAAD(name.getBytes(StandardCharsets.UTF_8));
            String value = Base64.encodeToString(cipher.getIV(), Base64.NO_WRAP) + ":" +
                Base64.encodeToString(cipher.doFinal(bytes), Base64.NO_WRAP);
            return store.edit().putString(name, value).commit();
        } catch (Exception e) {
            return false;
        } finally {
            Arrays.fill(bytes, (byte) 0);
        }
    }

    synchronized String read(String server, String user) {
        byte[] plain = null;
        try {
            String name = key(server, user);
            String value = store.getString(name, null);
            if (value == null) return null;
            String[] parts = value.split(":", -1);
            if (parts.length != 2) return null;
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.DECRYPT_MODE, secretKey(),
                new GCMParameterSpec(128, Base64.decode(parts[0], Base64.NO_WRAP)));
            cipher.updateAAD(name.getBytes(StandardCharsets.UTF_8));
            plain = cipher.doFinal(Base64.decode(parts[1], Base64.NO_WRAP));
            return new String(plain, StandardCharsets.UTF_8);
        } catch (Exception e) {
            return null;
        } finally {
            if (plain != null) Arrays.fill(plain, (byte) 0);
        }
    }
}
