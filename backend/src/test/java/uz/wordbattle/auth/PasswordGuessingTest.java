package uz.wordbattle.auth;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.clearInvocations;
import static org.mockito.Mockito.verify;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

/**
 * Guessing at one account from as many addresses as it takes. The limit on an
 * address is what every request here gets round, each of them coming from a new
 * one.
 */
@SpringBootTest(properties = "wordbattle.protection.sign-in.registrations-per-address-per-hour=2")
@AutoConfigureMockMvc
class PasswordGuessingTest {

    private static final String PASSWORD = "haqiqiy-parol-1";

    @Autowired
    private MockMvc mvc;

    @Autowired
    private ObjectMapper mapper;

    @MockitoSpyBean
    private PasswordEncoder encoder;

    /** One for every request of the whole class. */
    private static final AtomicInteger addresses = new AtomicInteger();

    private MockHttpServletResponse post(String path, Map<String, ?> body, String address) throws Exception {
        return mvc.perform(MockMvcRequestBuilders.post(path)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.writeValueAsString(body))
                        .with(request -> {
                            request.setRemoteAddr(address);
                            return request;
                        }))
                .andReturn()
                .getResponse();
    }

    private String newAddress() {
        int n = addresses.incrementAndGet();
        return "198.51." + n / 250 + "." + (n % 250 + 1);
    }

    private MockHttpServletResponse login(String nickname, String password) throws Exception {
        return post("/api/auth/login", Map.of("nickname", nickname, "password", password), newAddress());
    }

    private MockHttpServletResponse register(String nickname, String address) throws Exception {
        return post(
                "/api/auth/register",
                Map.of("nickname", nickname, "email", nickname + "@example.test", "password", PASSWORD,
                        "acceptedTerms", true),
                address);
    }

    private String codeOf(MockHttpServletResponse response) throws Exception {
        JsonNode body = mapper.readTree(response.getContentAsString());
        return body.path("code").asText() + " / " + body.path("message").asText();
    }

    @Test
    void tenWrongPasswordsAreAllAnAccountIsTriedWith() throws Exception {
        assertThat(register("taxmin_a", newAddress()).getStatus()).isEqualTo(200);

        for (int i = 0; i < 10; i++) assertThat(login("taxmin_a", "yolgon-" + i).getStatus()).isEqualTo(401);

        assertThat(login("taxmin_a", "yolgon-11").getStatus()).isEqualTo(429);
        // However it is spelled, and right or not: the answer may not tell which.
        assertThat(login(" TAXMIN_A ", "yolgon-12").getStatus()).isEqualTo(429);
        assertThat(login("taxmin_a", PASSWORD).getStatus()).isEqualTo(429);
        // Nobody else is any the worse for it.
        assertThat(register("taxmin_b", newAddress()).getStatus()).isEqualTo(200);
        assertThat(login("taxmin_b", PASSWORD).getStatus()).isEqualTo(200);
    }

    @Test
    void anAccountThatDoesNotExistIsAnsweredTheSame() throws Exception {
        assertThat(register("taxmin_c", newAddress()).getStatus()).isEqualTo(200);
        for (int i = 0; i < 12; i++) {
            MockHttpServletResponse known = login("taxmin_c", "yolgon-" + i);
            MockHttpServletResponse unknown = login("hech_kim", "yolgon-" + i);
            assertThat(unknown.getStatus()).as("attempt %d", i).isEqualTo(known.getStatus());
            assertThat(codeOf(unknown)).isEqualTo(codeOf(known));
        }
    }

    /** Checking a password takes a tenth of a second, which was the whole difference between the two. */
    @Test
    void norDoesTheTimeTellThemApart() throws Exception {
        clearInvocations(encoder);

        assertThat(login("umuman_yoq", "biror-parol-1").getStatus()).isEqualTo(401);

        verify(encoder).matches(anyString(), any());
    }

    @Test
    void signingInUsesNothingUp() throws Exception {
        assertThat(register("taxmin_d", newAddress()).getStatus()).isEqualTo(200);
        for (int i = 0; i < 15; i++) assertThat(login("taxmin_d", PASSWORD).getStatus()).isEqualTo(200);
    }

    @Test
    void wrongResetCodesAreCountedByTheEmail() throws Exception {
        for (String email : List.of("biror@example.test", "Biror@Example.Test ")) {
            for (int i = 0; i < 5; i++) {
                assertThat(reset(email, "0000000" + i, "yangi-parol-1").getStatus()).isEqualTo(400);
            }
        }
        // A password that would not do says nothing about the code, and is not a guess at it.
        assertThat(reset("boshqa@example.test", "1", "qisqa").getStatus()).isEqualTo(400);

        assertThat(reset("biror@example.test", "00000011", "yangi-parol-1").getStatus()).isEqualTo(429);
        assertThat(reset("boshqa@example.test", "00000011", "yangi-parol-1").getStatus()).isEqualTo(400);
    }

    private MockHttpServletResponse reset(String email, String code, String password) throws Exception {
        return post(
                "/api/auth/password-reset/complete",
                Map.of("email", email, "code", code, "newPassword", password),
                newAddress());
    }

    /** Only the accounts that were opened count, and a neighbour on the same line is the same address. */
    @Test
    void oneAddressOpensOnlySoManyAccounts() throws Exception {
        String home = "2001:db8:1:2::1";
        assertThat(register("admin", home).getStatus()).isEqualTo(400);
        assertThat(register("admin", home).getStatus()).isEqualTo(400);
        assertThat(register("uy_a", home).getStatus()).isEqualTo(200);
        assertThat(register("uy_b", "2001:db8:1:2:ffff::7").getStatus()).isEqualTo(200);

        MockHttpServletResponse refused = register("uy_c", "2001:db8:1:2:abcd:1:2:3");

        assertThat(refused.getStatus()).isEqualTo(429);
        assertThat(codeOf(refused)).startsWith("too_many_registrations");
        assertThat(register("uy_d", "2001:db8:1:3::1").getStatus()).isEqualTo(200);
    }

    @Test
    void passwordsEverybodyHasAreNotTaken() throws Exception {
        for (String common : List.of("qwerty123", "Parol123", "salom123", "йцукен123", "1q2w3e4r", "taxmin_e1")) {
            MockHttpServletResponse refused = post(
                    "/api/auth/register",
                    Map.of("nickname", "taxmin_e1", "email", "e1@example.test", "password", common,
                            "acceptedTerms", true),
                    newAddress());
            assertThat(refused.getStatus()).as(common).isEqualTo(400);
            assertThat(codeOf(refused)).startsWith(common.equals("taxmin_e1") ? "password_is_nickname" : "password_too_common");
        }
    }
}
