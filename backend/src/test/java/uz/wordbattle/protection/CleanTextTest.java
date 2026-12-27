package uz.wordbattle.protection;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

class CleanTextTest {

    @Test
    void takesOutWhatNobodyCanSee() {
        assertThat(CleanText.of("Tosh\u202Ekent\u202C")).isEqualTo("Toshkent");
        assertThat(CleanText.of("\u2066a\u2069\u200Bb\u200E\u061C\uFEFF")).isEqualTo("ab");
        assertThat(CleanText.of("a\u0001\u001Bb\u0085")).isEqualTo("ab ".strip());
        assertThat(CleanText.of("ikki\nqator\tva\u2028uch")).isEqualTo("ikki qator va uch");
        assertThat(CleanText.of(" \u202E \u200B ")).isEmpty();
        assertThat(CleanText.of(null)).isNull();
    }

    @Test
    void leavesWhatIsWritten() {
        for (String text : new String[] {"Farg'ona", "Oʻzbekiston", "Москва", "a  b", "👨\u200D👩\u200D👧 oila", "😀"}) {
            assertThat(CleanText.of(text)).isEqualTo(text);
        }
    }
}
