package uz.wordbattle.user;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Opening an account from what Google says about its owner. Asked of {@link
 * UserService} and not of the route in front of it: getting past that takes a
 * token Google has signed, and nothing below depends on one.
 */
@SpringBootTest
@AutoConfigureMockMvc
class GoogleSignInTest {

    @Autowired
    private UserService service;

    @Autowired
    private UserRepository users;

    @Autowired
    private PlatformTransactionManager transactionManager;

    /** The column holds 64 characters and Google allows more, so a long name used to be a 500 at the door. */
    @Test
    void aNameTooLongForTheColumnIsCutToFitIt() {
        assertThat(nameKeptFor("long-name", "a".repeat(100))).isEqualTo("a".repeat(64));
        assertThat(nameKeptFor("exact-name", "b".repeat(64))).isEqualTo("b".repeat(64));
    }

    /** An emoji is two characters to Java, and half of one is not text any screen can draw. */
    @Test
    void theCutNeverLeavesHalfAnEmojiBehind() {
        assertThat(nameKeptFor("emoji-on-the-cut", "a".repeat(63) + "😀 Aziza")).isEqualTo("a".repeat(63));
        assertThat(nameKeptFor("emoji-before-the-cut", "a".repeat(62) + "😀 Aziza"))
                .isEqualTo("a".repeat(62) + "😀");
    }

    /**
     * A double tap on "Google bilan kirish", or a retry over a slow connection:
     * two sign-ins that both find no account. The first is held open here with
     * its row written and not yet committed, which is the moment the second has
     * to arrive in.
     */
    @Test
    void twoFirstSignInsOfOneGoogleAccountEndUpInTheSameAccount() throws Exception {
        CompletableFuture<User> second = new CompletableFuture<>();

        long firstId = new TransactionTemplate(transactionManager).execute(status -> {
            User first = users.saveAndFlush(User.withGoogle("double-tap", "Aziza", Instant.now()));
            second.completeAsync(() -> service.findOrCreateByGoogleSubject("double-tap", "Aziza", true));
            pause();
            assertThat(second).as("the second sign-in has to be waiting for the first").isNotDone();
            return first.getId();
        });

        assertThat(second.get(5, TimeUnit.SECONDS).getId()).isEqualTo(firstId);
    }

    private String nameKeptFor(String subject, String googleName) {
        Long id = service.findOrCreateByGoogleSubject(subject, googleName, true).getId();
        return users.findById(id).orElseThrow().getDisplayName();
    }

    private static void pause() {
        try {
            Thread.sleep(500);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
