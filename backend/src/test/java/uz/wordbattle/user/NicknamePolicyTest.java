package uz.wordbattle.user;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;
import java.util.Set;
import org.junit.jupiter.api.Test;
import uz.wordbattle.user.NicknamePolicy.Result;

class NicknamePolicyTest {

    @Test
    void acceptsTheDocumentedAlphabet() {
        assertThat(NicknamePolicy.validate("jasur_07")).isEqualTo(Result.OK);
        assertThat(NicknamePolicy.validate("sardor.eng")).isEqualTo(Result.OK);
        assertThat(NicknamePolicy.validate("MALIKA_X")).isEqualTo(Result.OK);
    }

    @Test
    void rejectsShortLongAndForeignCharacters() {
        assertThat(NicknamePolicy.validate("ab")).isEqualTo(Result.TOO_SHORT);
        assertThat(NicknamePolicy.validate("a".repeat(17))).isEqualTo(Result.TOO_LONG);
        assertThat(NicknamePolicy.validate("jasur 07")).isEqualTo(Result.BAD_CHARACTERS);
        assertThat(NicknamePolicy.validate("жасур")).isEqualTo(Result.BAD_CHARACTERS);
        assertThat(NicknamePolicy.validate("admin")).isEqualTo(Result.RESERVED);
    }

    @Test
    void rejectsWhatNobodyShouldHaveToRead() {
        assertThat(NicknamePolicy.validate("jalab_bek")).isEqualTo(Result.OFFENSIVE);
        assertThat(NicknamePolicy.validate("F.u.c.K")).isEqualTo(Result.OFFENSIVE);
        assertThat(NicknamePolicy.messageFor(Result.OFFENSIVE)).isNotBlank();
        assertThat(NicknamePolicy.validate("dildora")).isEqualTo(Result.OK);
        // Nothing built on such a name is offered in its place.
        assertThat(NicknamePolicy.suggestions("jalab", taken -> false)).isEmpty();
    }

    /** Next to nobody sees the difference, and it is why somebody would want one. */
    @Test
    void aReservedNameIsReservedHoweverItIsPadded() {
        for (String name : List.of("admin_", "_admin_", "support1", "a.d.m.i.n", "word.battle", "word_battle_1",
                "Moderator7", "bot_2026", "r_o_o_t", "system.01")) {
            assertThat(NicknamePolicy.validate(name)).as(name).isEqualTo(Result.RESERVED);
        }
        for (String name : List.of("robot_1", "adminbek", "botir_07", "supporter", "rooter", "_1_")) {
            assertThat(NicknamePolicy.validate(name)).as(name).isEqualTo(Result.OK);
        }
    }

    /** A free name can turn into one by what is hung on it, so what is offered is asked about as well. */
    @Test
    void suggestsNothingItWouldRefuse() {
        for (String wanted : List.of("suk", "ja_la", "malika_x", "fu", "pi")) {
            assertThat(NicknamePolicy.suggestions(wanted, taken -> false))
                    .allSatisfy(s -> assertThat(NicknamePolicy.validate(s)).isEqualTo(Result.OK));
        }
    }

    @Test
    void suggestionsAreFreeValidAndDistinct() {
        Set<String> taken = Set.of("malika_x", "malika_x_uz", "the_malika_x");
        List<String> suggestions = NicknamePolicy.suggestions("malika_x", taken::contains);

        assertThat(suggestions).hasSize(3).doesNotHaveDuplicates();
        assertThat(suggestions).allSatisfy(s -> {
            assertThat(taken).doesNotContain(s);
            assertThat(NicknamePolicy.validate(s)).isEqualTo(Result.OK);
        });
    }

    @Test
    void suggestionsStayWithinTheLengthLimit() {
        List<String> suggestions = NicknamePolicy.suggestions("abcdefghijklmno", s -> false);
        assertThat(suggestions).allSatisfy(s -> assertThat(s.length()).isLessThanOrEqualTo(16));
    }
}
