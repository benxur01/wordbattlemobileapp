package uz.wordbattle.auth;

import java.time.Duration;
import java.util.Locale;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.protection.KeyedWindows;

/**
 * How many letters with a code in them one address may be sent, and how many go
 * out in a day altogether.
 *
 * <p>The cooldown on a code belongs to an account, and the address on it is
 * whatever somebody typed: with a new account for every letter, anybody's mailbox
 * could be filled from here — and the mail provider, asked for more than it
 * allows, stops sending for everybody.
 */
@Component
public class MailAllowance {

    private static final Logger log = LoggerFactory.getLogger(MailAllowance.class);
    private static final int MAX_ADDRESSES = 50_000;
    private static final String EVERYBODY = "";

    private final KeyedWindows<String> lastHour;
    private final KeyedWindows<String> lastDay;
    private final KeyedWindows<String> altogether;

    /** Says once a day at most that there is nothing left for anybody. */
    private final KeyedWindows<String> warnings = new KeyedWindows<>(1, Duration.ofDays(1), 1);

    public MailAllowance(AppProperties props) {
        AppProperties.Protection.Mail limits = props.protection().mail();
        this.lastHour = new KeyedWindows<>(limits.codesPerAddressPerHour(), Duration.ofHours(1), MAX_ADDRESSES);
        this.lastDay = new KeyedWindows<>(limits.codesPerAddressPerDay(), Duration.ofDays(1), MAX_ADDRESSES);
        this.altogether = new KeyedWindows<>(limits.codesPerDay(), Duration.ofDays(1), 1);
    }

    synchronized boolean hasRoom(String email) {
        String mailbox = mailboxOf(email);
        return lastHour.hasRoom(mailbox) && lastDay.hasRoom(mailbox) && altogether.hasRoom(EVERYBODY);
    }

    synchronized boolean tryTake(String email) {
        if (!hasRoom(email)) {
            if (!altogether.hasRoom(EVERYBODY) && warnings.tryTake(EVERYBODY)) {
                log.warn("The day's allowance of recovery letters is spent; none are sent until it comes back "
                        + "(wordbattle.protection.mail.codes-per-day)");
            }
            return false;
        }
        String mailbox = mailboxOf(email);
        lastHour.tryTake(mailbox);
        lastDay.tryTake(mailbox);
        altogether.tryTake(EVERYBODY);
        return true;
    }

    /** For a letter that never left. */
    synchronized void giveBack(String email) {
        String mailbox = mailboxOf(email);
        lastHour.giveBack(mailbox);
        lastDay.giveBack(mailbox);
        altogether.giveBack(EVERYBODY);
    }

    /**
     * The mailbox behind an address, which can be written in more ways than one:
     * what follows a plus is the reader's own label, and Gmail does not look at
     * the dots. Only for counting — the letter goes to the address as it was given.
     */
    static String mailboxOf(String email) {
        String address = email == null ? "" : email.trim().toLowerCase(Locale.ROOT);
        int at = address.lastIndexOf('@');
        if (at <= 0) return address;
        String local = address.substring(0, at);
        String domain = address.substring(at + 1);
        int label = local.indexOf('+');
        if (label > 0) local = local.substring(0, label);
        if (domain.equals("gmail.com") || domain.equals("googlemail.com")) {
            local = local.replace(".", "");
            domain = "gmail.com";
        }
        return local + "@" + domain;
    }

    @Scheduled(fixedDelay = 10 * 60 * 1000L)
    void forgetIdle() {
        lastHour.sweep();
        lastDay.sweep();
    }
}
