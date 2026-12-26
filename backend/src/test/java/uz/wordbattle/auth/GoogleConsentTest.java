package uz.wordbattle.auth;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.BDDMockito.given;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Instant;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;

/**
 * "Google bilan kirish" is one button for two things, and only one of them needs
 * the terms accepted: opening an account. Through the route, with a stand-in for
 * the part that asks whether Google signed the token.
 */
@SpringBootTest
@AutoConfigureMockMvc
class GoogleConsentTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private UserRepository users;

    @MockitoBean
    private GoogleAuthService google;

    @BeforeEach
    void googleVouchesFor() {
        given(google.verify("yangi")).willReturn(new GoogleAuthService.GoogleUser("consent-new", null, "Aziza"));
        given(google.verify("eski")).willReturn(new GoogleAuthService.GoogleUser("consent-old", null, "Jasur"));
    }

    @Test
    void aFirstSignInOpensNothingUntilTheTermsAreAccepted() throws Exception {
        for (String unsaid : new String[] {"", ",\"acceptedTerms\":false", ",\"acceptedTerms\":null"}) {
            signIn("yangi", unsaid)
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("terms_required"))
                    .andExpect(jsonPath("$.token").doesNotExist());
        }
        assertThat(users.findByGoogleSubject("consent-new")).isEmpty();

        // The token Google gave is not spent by the question: the same one is
        // sent again with the answer.
        signIn("yangi", ",\"acceptedTerms\":true")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.needsNickname").value(true));

        User opened = users.findByGoogleSubject("consent-new").orElseThrow();
        assertThat(opened.getTermsAcceptedAt()).isBetween(opened.getCreatedAt().minusSeconds(1), Instant.now());

        // From now on it is a sign-in like any other, and the date stays put.
        signIn("yangi", "").andExpect(status().isOk());
        assertThat(users.findByGoogleSubject("consent-new").orElseThrow().getTermsAcceptedAt())
                .isEqualTo(opened.getTermsAcceptedAt());
    }

    @Test
    void anAccountFromBeforeTheQuestionSignsInAsEver() throws Exception {
        long id = users.save(User.withGoogle("consent-old", "Jasur", null)).getId();

        signIn("eski", "").andExpect(status().isOk()).andExpect(jsonPath("$.user.id").value(id));

        assertThat(users.findById(id).orElseThrow().getTermsAcceptedAt()).isNull();
    }

    private ResultActions signIn(String idToken, String terms) throws Exception {
        return mvc.perform(post("/api/auth/google")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"idToken\":\"" + idToken + "\"" + terms + "}"));
    }
}
