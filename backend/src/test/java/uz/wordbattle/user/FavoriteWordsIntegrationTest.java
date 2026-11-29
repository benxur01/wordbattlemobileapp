package uz.wordbattle.user;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;

@SpringBootTest
@AutoConfigureMockMvc
class FavoriteWordsIntegrationTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private FavoriteWordRepository favoriteWords;

    @Test
    void bookmarksListsRemovesAndClearsOnAccountDeletion() throws Exception {
        String body = mvc.perform(post("/api/auth/dev")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"displayName\":\"Dilshod\"}"))
                .andExpect(status().isOk())
                .andReturn()
                .getResponse()
                .getContentAsString();
        String token = mapper.readTree(body).get("token").asText();
        long userId = mapper.readTree(body).get("user").get("id").asLong();

        mvc.perform(get("/api/users/me/favorites").header("Authorization", "Bearer " + token))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(0));

        mvc.perform(post("/api/users/me/favorites")
                        .header("Authorization", "Bearer " + token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"word\":\"Lantern\",\"ipa\":\"/ˈlæntən/\",\"meaning\":\"fonar\"}"))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.word").value("lantern"))
                .andExpect(jsonPath("$.meaning").value("fonar"));

        mvc.perform(post("/api/users/me/favorites")
                        .header("Authorization", "Bearer " + token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"word\":\"Apex\",\"ipa\":\"/ˈeɪpeks/\",\"meaning\":\"cho'qqi\"}"))
                .andExpect(status().isCreated());

        mvc.perform(get("/api/users/me/favorites").header("Authorization", "Bearer " + token))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(2));

        mvc.perform(post("/api/users/me/favorites")
                        .header("Authorization", "Bearer " + token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"word\":\"123\"}"))
                .andExpect(status().isBadRequest());

        mvc.perform(delete("/api/users/me/favorites/Lantern").header("Authorization", "Bearer " + token))
                .andExpect(status().isNoContent());

        assertThat(favoriteWords.countByUserId(userId)).isEqualTo(1);

        mvc.perform(delete("/api/users/me").header("Authorization", "Bearer " + token))
                .andExpect(status().isNoContent());

        assertThat(favoriteWords.countByUserId(userId)).isZero();
    }
}
