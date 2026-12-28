package uz.wordbattle.tournament;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.JsonNode;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import org.assertj.core.api.ThrowableAssert.ThrowingCallable;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import uz.wordbattle.admin.AdminAuditLog;
import uz.wordbattle.admin.AdminAuditLogRepository;
import uz.wordbattle.admin.PanelSession;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.ws.OnlinePlayers;
import uz.wordbattle.ws.OnlinePlayers.Phone;
import uz.wordbattle.ws.SocketRegistry;

/**
 * Taking somebody back out of a bracket that has not started. There was no way
 * to: an organizer with a wrong name on the list, or a pair one of whom had
 * since found another partner, could only call the whole tournament off and
 * begin again.
 */
@SpringBootTest
@AutoConfigureMockMvc
class TournamentRemovalTest {

    /** Above anybody another test has put on the ladder, for as long as one of these lasts. */
    private static final double TOP = 5_000_000;

    @Autowired
    private PanelSession panel;

    @Autowired
    private MockMvc mvc;

    @Autowired
    private TournamentService tournaments;

    @Autowired
    private TournamentParticipantRepository participantRepo;

    @Autowired
    private FriendService friends;

    @Autowired
    private UserRepository users;

    @Autowired
    private AdminAuditLogRepository auditLog;

    @Autowired
    private JwtService jwt;

    @Autowired
    private SocketRegistry sockets;

    @Autowired
    private PlatformTransactionManager transactionManager;

    private final List<Long> onTheLadder = new ArrayList<>();
    private OnlinePlayers online;
    private long organizerId;

    @BeforeEach
    void openTheApp() {
        online = new OnlinePlayers(sockets);
        organizerId = player("Tashkilotchi");
    }

    @AfterEach
    void closeTheApp() {
        online.disconnectAll();
        onTheLadder.forEach(id -> setRating(id, 400));
    }

    @Test
    void theOrganizerTakesASeatBackAndGivesItToSomebodyElse() throws Exception {
        TournamentEntity tournament = friendly("Do'stlar", TournamentEntity.Format.SOLO);
        long invited = friend("Taklif qilingan");
        long accepted = friend("Rozi bo'lgan");
        tournaments.inviteByUser(organizerId, tournament.getId(), invited);
        tournaments.inviteByUser(organizerId, tournament.getId(), accepted);
        tournaments.accept(accepted, tournament.getId());
        Phone invitedPhone = online.connect(invited);
        Phone acceptedPhone = online.connect(accepted);
        long audited = auditLog.count();

        remove(organizerId, tournament, invited).andExpect(status().isOk());
        remove(organizerId, tournament, accepted).andExpect(status().isOk());

        assertThat(seats(tournament)).isEmpty();
        assertThat(tournaments.mine(invited).invites()).isEmpty();
        assertThat(invitedPhone.payloadOf("tournament.removed").path("message").asText())
                .isEqualTo("«Do'stlar» turniriga taklif qaytarib olindi");
        JsonNode told = acceptedPhone.payloadOf("tournament.removed");
        assertThat(told.path("tournamentId").asLong()).isEqualTo(tournament.getId());
        assertThat(told.path("name").asText()).isEqualTo("Do'stlar");
        assertThat(told.path("message").asText())
                .isEqualTo("Siz «Do'stlar» turniri qatnashchilari ro'yxatidan chiqarildingiz");
        assertThat(auditLog.count()).as("a player running their own tournament is not an admin").isEqualTo(audited);

        // An answer that was on its way when the seat went has nothing to answer.
        refused(() -> tournaments.accept(invited, tournament.getId()), "invite_not_found");

        // Four others take the places, one of them the player who had just left one.
        for (long next : new long[] {friend("Bir"), friend("Ikki"), friend("Uch"), accepted}) {
            tournaments.inviteByUser(organizerId, tournament.getId(), next);
            tournaments.accept(next, tournament.getId());
        }
        assertThat(tournaments.startByUser(organizerId, tournament.getId()).getStatus())
                .isEqualTo(TournamentEntity.Status.IN_PROGRESS);
    }

    @Test
    void aTeamsSeatGoesWholeAndLeavesBothFreeToPlayBesideSomebodyElse() throws Exception {
        TournamentEntity tournament = friendly("Juftlar", TournamentEntity.Format.TEAM);
        long one = friend("Juft bir");
        long two = friend("Juft ikki");
        long three = friend("Juft uch");
        tournaments.inviteTeamByUser(organizerId, tournament.getId(), one, two);
        tournaments.accept(one, tournament.getId());
        Phone phoneOne = online.connect(one);
        Phone phoneTwo = online.connect(two);
        refused(() -> tournaments.inviteTeamByUser(organizerId, tournament.getId(), two, three), "already_seated");

        // Named by the half that is not the seat's first.
        remove(organizerId, tournament, two).andExpect(status().isOk());

        assertThat(seats(tournament)).isEmpty();
        assertThat(phoneOne.payloadOf("tournament.removed").path("message").asText())
                .isEqualTo("Jamoangiz «Juftlar» turniri qatnashchilari ro'yxatidan chiqarildi");
        assertThat(phoneTwo.payloadOf("tournament.removed").path("message").asText())
                .isEqualTo("«Juftlar» turniriga taklif qaytarib olindi");

        tournaments.inviteTeamByUser(organizerId, tournament.getId(), two, three);
        assertThat(seats(tournament)).containsExactly(Set.of(two, three));
        // And back to how it was, which is one more pair one of them has left.
        remove(organizerId, tournament, three).andExpect(status().isOk());
        tournaments.inviteTeamByUser(organizerId, tournament.getId(), one, two);
        assertThat(seats(tournament)).containsExactly(Set.of(one, two));
        assertThat(participantRepo.findSeatOf(tournament.getId(), one).orElseThrow().getStatus())
                .as("asked again, and not taken for the yes of before")
                .isEqualTo(TournamentParticipant.Status.INVITED);
    }

    /** A no is what leaves a pair half empty, and its other half with a seat nobody can use. */
    @Test
    void aSeatOneOfTheTwoTurnedDownCanBeTakenBackAndOnlyTheOtherIsTold() throws Exception {
        TournamentEntity tournament = friendly("Rad etilgan", TournamentEntity.Format.TEAM);
        long willing = friend("Istagan");
        long unwilling = friend("Istamagan");
        tournaments.inviteTeamByUser(organizerId, tournament.getId(), willing, unwilling);
        tournaments.accept(willing, tournament.getId());
        tournaments.decline(unwilling, tournament.getId());
        Phone willingPhone = online.connect(willing);
        Phone unwillingPhone = online.connect(unwilling);

        remove(organizerId, tournament, willing).andExpect(status().isOk());

        assertThat(seats(tournament)).isEmpty();
        assertThat(willingPhone.types()).contains("tournament.removed");
        assertThat(unwillingPhone.types()).doesNotContain("tournament.removed");
    }

    @Test
    void onlyTheOrganizerMayAndOnlySomebodyWhoIsThere() throws Exception {
        TournamentEntity tournament = friendly("Ruxsat", TournamentEntity.Format.SOLO);
        long seated = friend("O'tirgan");
        tournaments.inviteByUser(organizerId, tournament.getId(), seated);

        remove(seated, tournament, seated)
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.code").value("not_organizer"));
        remove(organizerId, tournament, friend("Ro'yxatda yo'q"))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.code").value("participant_not_found"))
                .andExpect(jsonPath("$.message").value("Bu o'yinchi turnir ro'yxatida yo'q"));
        mvc.perform(post("/api/tournaments/" + tournament.getId() + "/remove")
                        .header("Authorization", bearer(organizerId))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("validation_failed"));
        mvc.perform(post("/api/admin/tournaments/" + tournament.getId() + "/remove")
                        .header("Authorization", bearer(organizerId))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"userId\":" + seated + "}"))
                .andExpect(status().isForbidden());

        assertThat(seats(tournament)).containsExactly(Set.of(seated));
    }

    @Test
    void nobodyIsTakenOutOfABracketThatHasStarted() throws Exception {
        TournamentEntity tournament = friendly("Boshlangan", TournamentEntity.Format.SOLO);
        List<Long> seated = new ArrayList<>();
        for (int i = 0; i < 4; i++) {
            seated.add(friend("Boshlangan " + i));
            tournaments.inviteByUser(organizerId, tournament.getId(), seated.get(i));
            tournaments.accept(seated.get(i), tournament.getId());
        }
        tournaments.startByUser(organizerId, tournament.getId());

        remove(organizerId, tournament, seated.get(0))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("tournament_not_open"))
                .andExpect(jsonPath("$.message")
                        .value("Faqat hali boshlanmagan turnirdan o'yinchini chiqarish mumkin"));
        tournaments.cancelByUser(organizerId, tournament.getId());
        remove(organizerId, tournament, seated.get(0))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("tournament_not_open"));

        assertThat(seats(tournament)).hasSize(4);
    }

    /** An organizer seats themselves the way a stranger would, and until now could not get up again. */
    @Test
    void theOrganizersOwnSeatIsOneLikeAnyOther() throws Exception {
        TournamentEntity tournament =
                tournaments.createByUser(organizerId, "O'zim ham", 4, TournamentEntity.Visibility.PUBLIC);
        tournaments.join(organizerId, tournament.getId());
        Phone phone = online.connect(organizerId);

        remove(organizerId, tournament, organizerId).andExpect(status().isOk());

        assertThat(seats(tournament)).isEmpty();
        assertThat(phone.types()).as("they know, they did it").doesNotContain("tournament.removed");
        // It is still theirs to run, and to sit down in again.
        tournaments.join(organizerId, tournament.getId());
        assertThat(seats(tournament)).containsExactly(Set.of(organizerId));
        tournaments.cancelByUser(organizerId, tournament.getId());
    }

    @Test
    void anAdminDoesTheSameInAnybodysBracketAndItIsWrittenDown() throws Exception {
        long adminId = admin();
        TournamentEntity tournament = friendly("Admin aralashdi", TournamentEntity.Format.TEAM);
        long one = friend("Admin bir");
        long two = friend("Admin ikki");
        tournaments.inviteTeamByUser(organizerId, tournament.getId(), one, two);
        Phone organizer = online.connect(organizerId);

        mvc.perform(post("/api/admin/tournaments/" + tournament.getId() + "/remove")
                        .headers(panel.of(session(adminId)))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"userId\":" + one + "}"))
                .andExpect(status().isOk());

        assertThat(seats(tournament)).isEmpty();
        assertThat(organizer.types()).as("their list has changed under them").contains("tournament.bracket_update");
        assertThat(auditLog.findAll())
                .filteredOn(entry -> entry.getAction().equals("tournament_remove")
                        && entry.getAdminUserId() == adminId)
                .allSatisfy(entry -> assertThat(entry.getDetail()).isEqualTo("Admin aralashdi"))
                .extracting(AdminAuditLog::getTargetUserId)
                .containsExactlyInAnyOrder(one, two);
    }

    /** Nobody picks who plays in a Global bracket, so the next on the ladder does — and never the player just taken out. */
    @Test
    void theLadderFillsASeatTakenBackFromAGlobalBracket() {
        long adminId = admin();
        List<Long> ladder = ladder("grsolo", 6);
        TournamentEntity tournament = tournaments.createGlobalTournament(4, 0);
        tournaments.inviteTopRankedSolo(tournament);
        assertThat(asked(tournament)).containsExactlyInAnyOrderElementsOf(ladder.subList(0, 4));
        Phone best = online.connect(ladder.get(0));
        Phone next = online.connect(ladder.get(4));

        tournaments.remove(adminId, tournament.getId(), ladder.get(0));

        assertThat(best.types()).contains("tournament.removed");
        assertThat(next.types()).contains("tournament.invite");
        assertThat(asked(tournament)).containsExactlyInAnyOrderElementsOf(ladder.subList(1, 5));
        // Asked for a second time there is no seat left to take back, and nobody to fill it with.
        tournaments.remove(adminId, tournament.getId(), ladder.get(0));
        assertThat(asked(tournament)).containsExactlyInAnyOrderElementsOf(ladder.subList(1, 5));
        // Nor does the next refusal bring them back.
        tournaments.decline(ladder.get(1), tournament.getId());
        assertThat(asked(tournament)).containsExactlyInAnyOrderElementsOf(ladder.subList(2, 6));
        assertThat(auditLog.findAll())
                .filteredOn(entry -> entry.getAction().equals("tournament_remove")
                        && entry.getAdminUserId() == adminId)
                .extracting(AdminAuditLog::getTargetUserId)
                .containsExactly(ladder.get(0));
        tournaments.cancel(adminId, tournament.getId());
    }

    @Test
    void theLadderFillsAWholeTeamsSeat() {
        long adminId = admin();
        List<Long> ladder = ladder("grteam", 11);
        TournamentEntity tournament = tournaments.createGlobalTeamTournament(4, 0);
        tournaments.inviteTopRankedTeam(tournament);
        // Strongest with weakest, so the first sits beside the eighth.
        assertThat(seats(tournament)).contains(Set.of(ladder.get(0), ladder.get(7)));

        tournaments.remove(adminId, tournament.getId(), ladder.get(7));

        assertThat(asked(tournament)).containsExactlyInAnyOrder(
                ladder.get(1), ladder.get(2), ladder.get(3), ladder.get(4),
                ladder.get(5), ladder.get(6), ladder.get(8), ladder.get(9));
        assertThat(seats(tournament)).contains(Set.of(ladder.get(8), ladder.get(9)));
        // A refusal in another seat goes past the two who were taken out.
        tournaments.decline(ladder.get(1), tournament.getId());
        assertThat(asked(tournament)).contains(ladder.get(10)).doesNotContain(ladder.get(0), ladder.get(7));
        tournaments.cancel(adminId, tournament.getId());
    }

    // --------------------------------------------------------------- helpers

    private ResultActions remove(long callerId, TournamentEntity tournament, long userId) throws Exception {
        return mvc.perform(post("/api/tournaments/" + tournament.getId() + "/remove")
                .header("Authorization", bearer(callerId))
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"userId\":" + userId + "}"));
    }

    private static void refused(ThrowingCallable call, String code) {
        assertThatThrownBy(call)
                .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.code()).isEqualTo(code));
    }

    private TournamentEntity friendly(String name, TournamentEntity.Format format) {
        return tournaments.createByUser(organizerId, name, 4, TournamentEntity.Visibility.PRIVATE, format);
    }

    /** Everybody each seat is held by, whatever they answered. */
    private List<Set<Long>> seats(TournamentEntity tournament) {
        return tournaments.participantViews(tournament.getId()).stream()
                .map(seat -> seat.partnerUserId() == null
                        ? Set.of(seat.userId())
                        : Set.of(seat.userId(), seat.partnerUserId()))
                .toList();
    }

    /** Whoever still owes this bracket an answer, in either half of a seat. */
    private List<Long> asked(TournamentEntity tournament) {
        List<Long> asked = new ArrayList<>();
        for (TournamentParticipantDto seat : tournaments.participantViews(tournament.getId())) {
            if ("invited".equals(seat.status())) asked.add(seat.userId());
            if ("invited".equals(seat.partnerStatus())) asked.add(seat.partnerUserId());
        }
        return asked;
    }

    private String bearer(long userId) {
        return "Bearer " + session(userId);
    }

    private String session(long userId) {
        return jwt.issue(userId, users.findById(userId).orElseThrow().getTokenGeneration());
    }

    private long friend(String name) {
        long id = player(name);
        friends.accept(id, friends.sendRequest(organizerId, id).getId());
        return id;
    }

    private long player(String name) {
        return users.save(User.withoutProvider(name)).getId();
    }

    private long admin() {
        long id = player("Admin");
        new TransactionTemplate(transactionManager)
                .executeWithoutResult(status -> assertThat(users.grantAdmin(id)).isEqualTo(1));
        return id;
    }

    /** {@code count} players with nobody above them, the best first. */
    private List<Long> ladder(String prefix, int count) {
        for (int i = 0; i < count; i++) {
            User user = User.withoutProvider(prefix + i);
            user.setNickname(prefix + i);
            user.setRating(TOP - i);
            onTheLadder.add(users.save(user).getId());
        }
        return List.copyOf(onTheLadder);
    }

    private void setRating(long id, double rating) {
        User user = users.findById(id).orElseThrow();
        user.setRating(rating);
        users.save(user);
    }
}
