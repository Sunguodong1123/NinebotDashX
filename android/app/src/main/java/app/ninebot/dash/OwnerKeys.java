package app.ninebot.dash;

import android.content.*;
import android.security.keystore.*;
import android.util.Base64;
import java.security.*;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;
import java.util.Arrays;

final class OwnerKeys {
    private final SharedPreferences prefs;
    private static final String ALIAS="dash.owner.pairing.v1";
    OwnerKeys(Context c){prefs=c.getSharedPreferences("owner_records",Context.MODE_PRIVATE);}
    private SecretKey key()throws Exception{
        KeyStore store=KeyStore.getInstance("AndroidKeyStore");store.load(null);
        if(store.containsAlias(ALIAS))return (SecretKey)store.getKey(ALIAS,null);
        KeyGenerator gen=KeyGenerator.getInstance("AES","AndroidKeyStore");
        gen.init(new KeyGenParameterSpec.Builder(ALIAS,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).setKeySize(256).build());
        return gen.generateKey();
    }
    byte[] load(String id)throws Exception{
        String entry=prefs.getString(id,null);if(entry==null)return null;
        byte[] sealed=Base64.decode(entry,Base64.NO_WRAP);
        Cipher c=Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.DECRYPT_MODE,key(),new GCMParameterSpec(128,Arrays.copyOf(sealed,12)));
        c.updateAAD(id.getBytes("UTF-8"));return c.doFinal(Arrays.copyOfRange(sealed,12,sealed.length));
    }
    byte[] candidate(String id)throws Exception{
        byte[] cached=load(id);if(cached!=null)return cached;
        byte[] value=new byte[32];new SecureRandom().nextBytes(value);
        save(id,value);
        return value;
    }
    void save(String id,byte[] value)throws Exception{
        Cipher c=Cipher.getInstance("AES/GCM/NoPadding");c.init(Cipher.ENCRYPT_MODE,key());c.updateAAD(id.getBytes("UTF-8"));
        byte[] encrypted=c.doFinal(value),iv=c.getIV(),all=Arrays.copyOf(iv,iv.length+encrypted.length);System.arraycopy(encrypted,0,all,iv.length,encrypted.length);
        if(!prefs.edit().putString(id,Base64.encodeToString(all,Base64.NO_WRAP)).commit())throw new java.io.IOException("本机记录未保存");
    }
}
