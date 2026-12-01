package uz.wordbattle.friend;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.time.Instant;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import uz.wordbattle.match.MatchEntity;
import uz.wordbattle.match.MatchEntity.EndReason;
import uz.wordbattle.match.MatchRepository;

@SpringBootTest
@AutoConfigureMockMvc
class FriendHeadToHeadIntegrationTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private MatchRepository matches;

    @Test
    void returnsHeadToHeadScorelineAndRejectsInvalidOpponents() throws Exception {
        JsonNode aliceAuth = devLogin("Alice");
        JsonNode bobAuth = devLogin("Bob");
        String aliceToken = aliceAuth.get("token").asText();
        long aliceId = aliceAuth.get("user").get("id").asLong();
        long bobId = bobAuth.get("user").get("id").asLong();

        // Empty history before first duel
        mvc.perform(get("/api/friends/{id}/head-to-head", bobId)
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.totalMatches").value(0))
                .andExpect(jsonPath("$.wins").value(0))
                .andExpect(jsonPath("$.losses").value(0))
                .andExpect(jsonPath("$.recentMatches.length()").value(0));

        Instant t1 = Instant.now().minusSeconds(600);
        Instant t2 = Instant.now().minusSeconds(300);
        saveMatch(aliceId, bobId, bobId, 11, t1);
        saveMatch(bobId, aliceId, aliceId, 17, t2);

        mvc.perform(get("/api/friends/{id}/head-to-head", bobId)
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.opponent.id").value(bobId))
                .andExpect(jsonPath("$.totalMatches").value(2))
                .andExpect(jsonPath("$.wins").value(1))
                .andExpect(jsonPath("$.losses").value(1))
                .andExpect(jsonPath("$.myStreak").value(1))
                .andExpect(jsonPath("$.opponentStreak").value(0))
                .andExpect(jsonPath("$.bestChain").value(17))
                .andExpect(jsonPath("$.recentMatches.length()").value(2))
                .andExpect(jsonPath("$.recentMatches[0].won").value(true))
                .andExpect(jsonPath("$.recentMatches[1].won").value(false));

        // Self lookup -> 400; missing user -> 404
        mvc.perform(get("/api/friends/{id}/head-to-head", aliceId)
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isBadRequest());

        mvc.perform(get("/api/friends/{id}/head-to-head", 9999999L)
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isNotFound());
    }

    private JsonNode devLogin(String name) throws Exception {
        String raw = mvc.perform(post("/api/auth/dev")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"displayName\":\"" + name + "\"}"))
                .andExpect(status().isOk())
                .andReturn()
                .getResponse()
                .getContentAsString();
        return mapper.readTree(raw);
    }

    private void saveMatch(long p1, long p2, long winnerId, int chain, Instant finishedAt) {
        MatchEntity match = new MatchEntity(p1, p2, false, finishedAt.minusSeconds(90));
        match.setWinnerId(winnerId);
        match.setEndReason(EndReason.WORDS_LIMIT);
        match.setChainLength(chain);
        match.setPlayerOneRatingBefore(1200);
        match.setPlayerOneRatingAfter(winnerId == p1 ? 1218 : 1182);
        match.setPlayerTwoRatingBefore(1200.0);
        match.setPlayerTwoRatingAfter(winnerId == p2 ? 1218.0 : 1182.0);
        match.setFinishedAt(finishedAt);
        matches.saveAndFlush(match);
    }
}
