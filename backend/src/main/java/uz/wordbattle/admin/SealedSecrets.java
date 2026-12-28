package uz.wordbattle.admin;

import java.nio.ByteBuffer;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.Arrays;
import java.util.Base64;
import javax.crypto.Cipher;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;
import org.springframework.stereotype.Component;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.common.ApiException;

/**
 * The secrets of the authenticator apps as the database has them: AES-GCM, with a
 * key made for this alone from the one the server signs with. A copy of the
 * database is then not enough to make codes with.
 *
 * <p>Whose it is goes into the seal, so that one put into another account's row
 * does not open. Neither does any once {@code JWT_SECRET} has changed.
 */
@Component
class SealedSecrets {

    private static final String CIPHER = "AES/GCM/NoPadding";
    private static final int NONCE_BYTES = 12;
    private static final int TAG_BITS = 128;

    private final SecureRandom random = new SecureRandom();
    private final SecretKeySpec key;

    SealedSecrets(JwtService jwt) {
        this.key = new SecretKeySpec(jwt.keyFor("second factor secret"), "AES");
    }

    String seal(long userId, byte[] secret) {
        byte[] nonce = new byte[NONCE_BYTES];
        random.nextBytes(nonce);
        try {
            byte[] sealed = cipher(Cipher.ENCRYPT_MODE, userId, nonce).doFinal(secret);
            return Base64.getEncoder().encodeToString(ByteBuffer.allocate(NONCE_BYTES + sealed.length)
                    .put(nonce)
                    .put(sealed)
                    .array());
        } catch (GeneralSecurityException e) {
            // Every Java there is comes with it.
            throw new IllegalStateException(e);
        }
    }

    byte[] open(long userId, String sealed) {
        try {
            byte[] bytes = Base64.getDecoder().decode(sealed);
            return cipher(Cipher.DECRYPT_MODE, userId, Arrays.copyOf(bytes, NONCE_BYTES))
                    .doFinal(bytes, NONCE_BYTES, bytes.length - NONCE_BYTES);
        } catch (GeneralSecurityException | IllegalArgumentException e) {
            // Said without a cause: there is nothing in it but where it was thrown.
            throw ApiException.conflict(
                    "second_factor_unreadable",
                    "Serverning JWT_SECRET kaliti almashgan, ilovadagi kodni tekshirib bo'lmaydi — zaxira kod bilan kiring");
        }
    }

    private Cipher cipher(int mode, long userId, byte[] nonce) throws GeneralSecurityException {
        Cipher cipher = Cipher.getInstance(CIPHER);
        cipher.init(mode, key, new GCMParameterSpec(TAG_BITS, nonce));
        cipher.updateAAD(ByteBuffer.allocate(Long.BYTES).putLong(userId).array());
        return cipher;
    }
}
