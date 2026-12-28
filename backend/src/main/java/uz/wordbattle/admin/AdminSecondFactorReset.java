package uz.wordbattle.admin;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.stereotype.Component;
import uz.wordbattle.config.AppProperties;

/**
 * The way back in for an administrator who has lost the authenticator and the
 * recovery codes: {@code ADMIN_SECOND_FACTOR_RESET_USER_ID} takes the second
 * factor of one account away at the start. Like {@link AdminBootstrap} it can be
 * set only by whoever has the server itself.
 *
 * <p>It does so once. That it has is written beside the account, so that the
 * variable can be left set without the next restart taking away what was set up
 * in the meantime. A start without the variable, or with another account in it,
 * makes it good for this one again.
 *
 * <p>Nothing here stops the server from starting, and a value that is no number
 * is not repeated in the log: it may well be a code that was put in the wrong
 * place.
 */
@Component
class AdminSecondFactorReset implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(AdminSecondFactorReset.class);

    /** No account has it. */
    private static final long NOBODY = -1;

    private final AdminSecondFactors secondFactors;
    private final AppProperties.Admin admin;

    AdminSecondFactorReset(AdminSecondFactors secondFactors, AppProperties props) {
        this.secondFactors = secondFactors;
        this.admin = props.admin();
    }

    @Override
    public void run(ApplicationArguments args) {
        if (!admin.secondFactor()) {
            log.warn("ADMIN_SECOND_FACTOR=false: admin panel ikkinchi bosqichsiz ochiladi — administrator parolini "
                    + "bilgan odam hamma akkauntni boshqara oladi");
        }
        String configured = admin.secondFactorResetUserId() == null ? "" : admin.secondFactorResetUserId().trim();
        long userId;
        try {
            userId = configured.isEmpty() ? NOBODY : Long.parseLong(configured);
        } catch (NumberFormatException e) {
            log.error("ADMIN_SECOND_FACTOR_RESET_USER_ID raqam emas — hech narsa o'chirilmadi");
            return;
        }
        secondFactors.forgetResetsExcept(userId);
        if (userId == NOBODY) return;
        switch (secondFactors.reset(userId)) {
            case REMOVED -> log.warn(
                    "Admin {}: ikki bosqichli kirish va zaxira kodlar o'chirildi. Yangisini shu mashinada sozlang va "
                            + "ADMIN_SECOND_FACTOR_RESET_USER_ID ni olib tashlang",
                    userId);
            case NOTHING_THERE -> log.info("Admin {}: ikki bosqichli kirish sozlanmagan, o'chiradigan narsa yo'q", userId);
            case DONE_BEFORE -> log.info(
                    "Admin {}: ADMIN_SECOND_FACTOR_RESET_USER_ID o'z ishini avval bajargan, hech narsa o'chirilmadi. "
                            + "Yana kerak bo'lsa, serverni bir marta usiz ishga tushiring",
                    userId);
            case NO_SUCH_USER -> log.warn("ADMIN_SECOND_FACTOR_RESET_USER_ID: {} bunday foydalanuvchi yo'q", userId);
        }
    }
}
