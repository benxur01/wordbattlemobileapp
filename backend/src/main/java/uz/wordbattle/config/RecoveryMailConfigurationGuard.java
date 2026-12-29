package uz.wordbattle.config;

import jakarta.mail.internet.AddressException;
import jakarta.mail.internet.InternetAddress;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.env.Environment;
import org.springframework.core.env.Profiles;
import org.springframework.stereotype.Component;

/**
 * Refuses to start production with password recovery mail silently disabled.
 * Said aloud, with {@code MAIL_REQUIRED=false} and no {@code MAIL_HOST}, it may be.
 */
@Component
public class RecoveryMailConfigurationGuard {

    private static final Logger log = LoggerFactory.getLogger(RecoveryMailConfigurationGuard.class);

    public RecoveryMailConfigurationGuard(
            Environment environment,
            AppProperties props,
            @Value("${spring.mail.host:}") String host,
            @Value("${spring.mail.port:0}") int port,
            @Value("${spring.mail.username:}") String username,
            @Value("${spring.mail.password:}") String password,
            @Value("${spring.mail.properties.mail.smtp.auth:true}") boolean smtpAuth,
            @Value("${wordbattle.recovery.from:}") String from) {
        if (offOnPurpose(props.recovery().required(), host)) {
            log.warn("MAIL_REQUIRED=false va MAIL_HOST yo'q: tasdiqlash va parolni tiklash kodlari yuborilmaydi. "
                    + "Parolini unutgan o'yinchi akkauntiga qaytib kira olmaydi.");
            return;
        }
        verify(
                host,
                port,
                username,
                password,
                smtpAuth,
                from,
                environment.acceptsProfiles(Profiles.of(DatabasePasswordGuard.PRODUCTION_PROFILE)));
    }

    /** A mail server that is named has to be named rightly, whether one is required or not. */
    static boolean offOnPurpose(boolean required, String host) {
        return !required && (host == null || host.isBlank());
    }

    static void verify(
            String host, int port, String username, String password, boolean smtpAuth, String from, boolean production) {
        if (!production) return;
        if (host == null || host.isBlank()) {
            throw new IllegalStateException(
                    "MAIL_HOST berilmagan — production'da email tiklash ishlamaydi. "
                            + "Pochtasiz ishlatmoqchi bo'lsangiz, buni aniq ayting:  MAIL_REQUIRED=false");
        }
        if (port < 1 || port > 65535) {
            throw new IllegalStateException("MAIL_PORT noto'g'ri — 1 dan 65535 gacha qiymat bering.");
        }
        if (from == null || from.isBlank()) {
            throw new IllegalStateException("MAIL_FROM berilmagan — yuboruvchi email manzilini sozlang.");
        }
        try {
            new InternetAddress(from.trim(), true).validate();
        } catch (AddressException e) {
            throw new IllegalStateException("MAIL_FROM yaroqli email manzili bo'lishi kerak.", e);
        }
        if (smtpAuth && ((username == null || username.isBlank()) || (password == null || password.isBlank()))) {
            throw new IllegalStateException(
                    "SMTP autentifikatsiyasi yoqilgan — MAIL_USERNAME va MAIL_PASSWORD kerak.");
        }
    }
}
