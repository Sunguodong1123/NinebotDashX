package app.ninebot.dash;

import javax.crypto.Cipher;
import javax.crypto.spec.SecretKeySpec;
import java.security.*;
import java.util.Arrays;

/** Wire codec for the owner-confirmed V2 session. Instances belong to one connected GATT peer. */
final class OwnerSession {
    private static final byte[] SEED={(byte)0x97,(byte)0xcf,(byte)0xb8,2,(byte)0x84,0x41,0x43,(byte)0xde,0x56,0,0x2b,0x3b,0x34,0x78,0x0a,0x5d};
    private final Cipher cipher;
    private byte[] challenge=new byte[16];
    private long tx,rx;
    OwnerSession(byte[] name)throws GeneralSecurityException{
        cipher=Cipher.getInstance("AES/ECB/NoPadding");setKey(name,null);
    }
    void begin(byte[] nonce){if(nonce.length!=16)throw new IllegalArgumentException();challenge=nonce.clone();tx=rx=1;}
    void setKey(byte[] a,byte[] b)throws GeneralSecurityException{
        MessageDigest digest=MessageDigest.getInstance("SHA-1");
        digest.update(a==null?SEED:Arrays.copyOf(a,16));digest.update(b==null?SEED:Arrays.copyOf(b,16));
        cipher.init(Cipher.ENCRYPT_MODE,new SecretKeySpec(Arrays.copyOf(digest.digest(),16),"AES"));
    }
    private static int sum(byte[] body){int s=0;for(byte v:body)s+=v&255;return ~s&65535;}
    private byte[] block(long serial,int flag,int counter){
        byte[] b=new byte[16];b[0]=(byte)flag;for(int i=0;i<4;i++)b[4-i]=(byte)(serial>>>(i*8));
        System.arraycopy(challenge,0,b,5,8);b[15]=(byte)counter;return b;
    }
    private byte[] transform(byte[] body,long serial)throws GeneralSecurityException{
        byte[] out=body.clone();
        for(int i=0;i<body.length;i+=16){
            byte[] key=cipher.doFinal(serial==0?SEED:block(serial,1,1+i/16));
            for(int n=0;n<Math.min(16,body.length-i);n++)out[i+n]^=key[n];
        }return out;
    }
    private byte[] tag(byte[] header,byte[] body,long serial)throws GeneralSecurityException{
        byte[] tag=cipher.doFinal(block(serial,0x59,body.length));
        for(int i=0;i<3;i++)tag[i]^=header[i];tag=cipher.doFinal(tag);
        for(int i=0;i<body.length;i+=16){
            for(int n=0;n<Math.min(16,body.length-i);n++)tag[n]^=body[i+n];
            tag=cipher.doFinal(tag);
        }
        byte[] mask=cipher.doFinal(block(serial,1,0));for(int i=0;i<4;i++)tag[i]^=mask[i];
        return Arrays.copyOf(tag,4);
    }
    byte[] send(int dst,int command,int index,byte... payload)throws GeneralSecurityException{
        if(payload.length>242)throw new IllegalArgumentException("消息过长");
        byte[] wire=new byte[payload.length+13],body=new byte[payload.length+4];
        wire[0]=0x5a;wire[1]=(byte)0xa5;wire[2]=(byte)payload.length;
        body[0]=0x3e;body[1]=(byte)dst;body[2]=(byte)command;body[3]=(byte)index;
        System.arraycopy(payload,0,body,4,payload.length);
        long last=Math.max(tx,rx),s=last==0?0:last+1;
        if(s>0xffffffffL)throw new GeneralSecurityException("会话序号已满");
        System.arraycopy(transform(body,s),0,wire,3,body.length);
        int end=3+body.length;
        if(s==0){int crc=sum(body);wire[end+2]=(byte)crc;wire[end+3]=(byte)(crc>>>8);}
        else {System.arraycopy(tag(wire,body,s),0,wire,end,4);wire[end+4]=(byte)(s>>>8);wire[end+5]=(byte)s;}
        tx=s;return wire;
    }
    byte[] receive(byte[] wire)throws GeneralSecurityException{
        if(wire.length<13||wire.length>255||wire[0]!=0x5a||wire[1]!=(byte)0xa5||wire.length!=(wire[2]&255)+13)throw new GeneralSecurityException("蓝牙帧格式错误");
        int end=wire.length-6,low=(wire[end+4]&255)*256+(wire[end+5]&255);
        long high=rx&0xffff0000L;if(low<0x8000&&(rx&0x8000)!=0)high+=0x10000L;
        long s=high|low;
        if(s>0xffffffffL||(s==0?(rx!=0||tx!=0):s<=rx))throw new GeneralSecurityException("蓝牙序号失效");
        byte[] body=transform(Arrays.copyOfRange(wire,3,end),s);
        if(s==0){if(sum(body)!=((wire[end+2]&255)+(wire[end+3]&255)*256))throw new GeneralSecurityException("蓝牙校验失败");}
        else if(!MessageDigest.isEqual(tag(wire,body,s),Arrays.copyOfRange(wire,end,end+4)))throw new GeneralSecurityException("蓝牙认证失败");
        rx=s;return body;
    }
}
