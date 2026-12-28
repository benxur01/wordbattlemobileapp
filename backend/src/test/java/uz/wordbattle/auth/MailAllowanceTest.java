package uz.wordbattle.auth;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.mock;

import org.junit.jupiter.api.Test;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.config.AppProperties.Protection;
import uz.wordbattle.config.BuiltInDefaults;

class MailAllowanceTest {

    private static MailAllowance allowance(int perHour, int perDay, int altogether) {
        Protection defaults = BuiltInDefaults.protection();
        AppProperties props = mock(AppProperties.class);
        given(props.protection()).willReturn(new Protection(
                defaults.requests(),
                defaults.handshakes(),
                defaults.signIn(),
                new Protection.Mail(perHour, perDay, altogether),
                defaults.play(),
                defaults.pace()));
        return new MailAllowance(props);
    }

    @Test
    void theDayHoldsWhateverTheHourAllows() {
        MailAllowance allowance = allowance(0, 5, 0);
        for (int i = 0; i < 5; i++) assertThat(allowance.tryTake("jinni@example.test")).isTrue();
        assertThat(allowance.tryTake("jinni@example.test")).isFalse();
        assertThat(allowance.hasRoom("jinni@example.test")).isFalse();
        assertThat(allowance.tryTake("boshqa@example.test")).isTrue();
    }

    @Test
    void thereIsOneForEverybodyTogether() {
        MailAllowance allowance = allowance(3, 5, 4);
        for (int i = 0; i < 4; i++) assertThat(allowance.tryTake("a" + i + "@example.test")).isTrue();
        assertThat(allowance.tryTake("yana@example.test")).isFalse();

        // One that never left leaves room for another.
        allowance.giveBack("a0@example.test");
        assertThat(allowance.tryTake("yana@example.test")).isTrue();
    }

    @Test
    void aMailboxIsTheSameHoweverItIsWritten() {
        assertThat(MailAllowance.mailboxOf(" Ji.Nni+a@GMAIL.com")).isEqualTo("jinni@gmail.com");
        assertThat(MailAllowance.mailboxOf("jinni@googlemail.com")).isEqualTo("jinni@gmail.com");
        assertThat(MailAllowance.mailboxOf("ji.nni+a@mail.ru")).isEqualTo("ji.nni@mail.ru");
        assertThat(MailAllowance.mailboxOf("+a@mail.ru")).isEqualTo("+a@mail.ru");
        assertThat(MailAllowance.mailboxOf(null)).isEmpty();
    }
}
