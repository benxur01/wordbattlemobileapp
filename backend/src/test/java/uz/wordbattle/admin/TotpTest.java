package uz.wordbattle.admin;

import static org.assertj.core.api.Assertions.assertThat;

import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.time.Instant;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

class TotpTest {

    /** Of both RFCs' examples. */
    private static final byte[] SECRET = "12345678901234567890".getBytes(StandardCharsets.US_ASCII);

    /** RFC 6238, appendix B, the rows for SHA-1. It has eight digits there, of which an app shows the last six. */
    @ParameterizedTest
    @CsvSource({
        "59, 94287082",
        "1111111109, 07081804",
        "1111111111, 14050471",
        "1234567890, 89005924",
        "2000000000, 69279037",
        "20000000000, 65353130"
    })
    void isWhatTheStandardSaysItIs(long second, String eightDigits) {
        assertThat(Totp.codeAt(SECRET, Totp.stepAt(Instant.ofEpochSecond(second)))).isEqualTo(eightDigits.substring(2));
    }

    /** RFC 4226, appendix D, which has six. */
    @ParameterizedTest
    @CsvSource({
        "0, 755224", "1, 287082", "2, 359152", "3, 969429", "4, 338314",
        "5, 254676", "6, 287922", "7, 162583", "8, 399871", "9, 520489"
    })
    void soIsTheCounterUnderIt(long step, String code) {
        assertThat(Totp.codeAt(SECRET, step)).isEqualTo(code);
    }

    @Test
    void aClockMayBeOneStepOffAndNoMore() {
        Instant now = Instant.ofEpochSecond(1_800_000_015);
        long step = Totp.stepAt(now);
        for (long off = -1; off <= 1; off++) {
            assertThat(Totp.stepOf(SECRET, Totp.codeAt(SECRET, step + off), now)).as("%d off", off).hasValue(step + off);
        }
        for (long off : new long[] {-3, -2, 2, 3}) {
            assertThat(Totp.stepOf(SECRET, Totp.codeAt(SECRET, step + off), now)).as("%d off", off).isEmpty();
        }
        assertThat(Totp.stepOf(SECRET, "", now)).isEmpty();
        assertThat(Totp.stepOf(Totp.newSecret(new SecureRandom()), Totp.codeAt(SECRET, step), now)).isEmpty();
    }

    /** RFC 4648, section 10. */
    @ParameterizedTest
    @CsvSource({"f, MY", "fo, MZXQ", "foo, MZXW6", "foob, MZXW6YQ", "fooba, MZXW6YTB", "foobar, MZXW6YTBOI"})
    void theSecretIsSpelledAsTheAppsReadIt(String text, String base32) {
        assertThat(Totp.base32(text.getBytes(StandardCharsets.US_ASCII))).isEqualTo(base32);
    }

    @Test
    void theLinkIsTheOneTheAppsOpen() {
        assertThat(Totp.link(SECRET, "feruz_admin"))
                .isEqualTo("otpauth://totp/Word%20Battle:feruz_admin?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
                        + "&issuer=Word%20Battle&algorithm=SHA1&digits=6&period=30");
        assertThat(Totp.link(SECRET, "#5 & co")).contains("Battle:%235%20%26%20co?secret=");
    }
}
