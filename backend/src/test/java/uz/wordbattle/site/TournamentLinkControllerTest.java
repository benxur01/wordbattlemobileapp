package uz.wordbattle.site;

import static org.assertj.core.api.Assertions.assertThat;
import static org.hamcrest.Matchers.containsString;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.context.properties.bind.Binder;
import org.springframework.boot.context.properties.source.ConfigurationPropertySources;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.core.env.MapPropertySource;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.tournament.TournamentEntity;
import uz.wordbattle.tournament.TournamentRepository;
import uz.wordbattle.tournament.TournamentService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;

/** A shared tournament link, opened by somebody the server knows nothing about. */
@SpringBootTest
@AutoConfigureMockMvc
@ExtendWith(OutputCaptureExtension.class)
class TournamentLinkControllerTest {

    private static final String ANDROID =
            "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Mobile";
    private static final String IPHONE =
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Version/18.0 Mobile Safari";

    @Autowired
    private MockMvc mvc;

    @Autowired
    private TournamentService tournaments;

    @Autowired
    private TournamentRepository tournamentRepo;

    @Autowired
    private UserRepository users;

    private long organizerId;

    @BeforeEach
    void somebodyToOrganize() {
        organizerId = users.save(User.withoutProvider("Havola tashkilotchisi")).getId();
    }

    @Test
    void aPublicTournamentIsNamedAndItsPlayersAreNot() throws Exception {
        TournamentEntity tournament = open("Bahor <b>kubogi</b> & \"do'stlar\" {{INSTALL}}", TournamentEntity.Visibility.PUBLIC);
        long playerId = users.save(User.withoutProvider("Havoladagi o'yinchi")).getId();
        tournaments.join(playerId, tournament.getId());

        String page = page(get("/t/" + tournament.getId()).header("User-Agent", ANDROID));

        assertThat(page)
                .contains("<h1>«Bahor &lt;b&gt;kubogi&lt;/b&gt; &amp; &quot;do&#39;stlar&quot; {{INSTALL}}»"
                        + " — Word Battle turniri</h1>")
                .contains("<title>«Bahor &lt;b&gt;kubogi&lt;/b&gt;")
                .doesNotContain("<b>kubogi", "Havoladagi", "tashkilotchisi", "{{OPEN}}", "{{TITLE}}");
    }

    /** What the three have in common is that nobody outside should learn anything about them, not even that they exist. */
    @Test
    void aPrivateOneAGlobalOneAndOneThatNeverWasAreTheSamePage() throws Exception {
        long hidden = open("Oilaviy sir", TournamentEntity.Visibility.PRIVATE).getId();
        TournamentEntity global = tournaments.createGlobalTournament(4, 0);
        long unknown = global.getId() + 1_000_000;

        String page = page(get("/t/" + unknown).header("User-Agent", ANDROID));

        assertThat(page).contains("<h1>Word Battle turniri</h1>").contains("Ilovada ochish");
        assertThat(page(get("/t/" + hidden).header("User-Agent", ANDROID)))
                .isEqualTo(page.replace("/t/" + unknown, "/t/" + hidden).replace("%2Ft%2F" + unknown, "%2Ft%2F" + hidden));
        assertThat(page(get("/t/" + global.getId()).header("User-Agent", ANDROID)))
                .isEqualTo(page.replace("/t/" + unknown, "/t/" + global.getId())
                        .replace("%2Ft%2F" + unknown, "%2Ft%2F" + global.getId()));
        tournaments.cancel(organizerId, global.getId());
    }

    @Test
    void neitherIsAnIdThatIsNoNumberAnError() throws Exception {
        for (String id : List.of("abc", "-1", "1.5", "99999999999999999999999", "0x10", "salom dunyo", "<script>")) {
            assertThat(page(get("/t/{id}", id).header("User-Agent", ANDROID)))
                    .contains("<h1>Word Battle turniri</h1>")
                    .doesNotContain("intent:", "salom", "<script", "&lt;");
        }
    }

    /** Only Android can be asked to open the app from a page, and an iPhone shows an error for trying. */
    @Test
    void theButtonGoesToTheAppAndIsThereOnlyWhereItCanWork() throws Exception {
        long id = open("Tugma", TournamentEntity.Visibility.PUBLIC).getId();

        assertThat(page(get("https://play.example.uz/t/" + id).header("User-Agent", ANDROID)))
                .contains("href=\"intent://play.example.uz/t/" + id
                        + "#Intent;scheme=https;package=com.wordbattle.word_battle"
                        + ";S.browser_fallback_url=https%3A%2F%2Fplay.example.uz%2Ft%2F" + id + ";end\"");
        for (MockHttpServletRequestBuilder elsewhere : List.of(
                get("https://play.example.uz/t/" + id).header("User-Agent", IPHONE),
                get("https://play.example.uz/t/" + id))) {
            assertThat(page(elsewhere)).contains("Android telefonda oching").doesNotContain("intent:");
        }
    }

    @Test
    void aMadeUpHostIsNotRepeated() throws Exception {
        long id = open("Host", TournamentEntity.Visibility.PUBLIC).getId();

        String page = page(get("/t/" + id).header("User-Agent", ANDROID).with(request -> {
            request.setServerName("evil.example\" onclick=\"alert(1)");
            return request;
        }));

        assertThat(page).doesNotContain("evil", "onclick", "intent:");
    }

    @Test
    void thePageMayDoNothingButBeRead() throws Exception {
        long id = open("Sarlavhalar", TournamentEntity.Visibility.PUBLIC).getId();

        mvc.perform(get("/t/" + id))
                .andExpect(header().string("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; "
                        + "base-uri 'none'; form-action 'none'; frame-ancestors 'none'"))
                .andExpect(header().string("Referrer-Policy", "no-referrer"))
                .andExpect(header().string("X-Content-Type-Options", "nosniff"))
                .andExpect(header().string("X-Frame-Options", "DENY"))
                .andExpect(header().string("X-Robots-Tag", "noindex"))
                .andExpect(header().string("Cache-Control", containsString("no-store")));
        assertThat(page(get("/t/" + id))).doesNotContain("<script", "src=", "http://");
    }

    /** Reading the page is all that is open: nothing else under it is, nor any other way of asking. */
    @Test
    void nothingElseIsOpenedAlongWithIt() throws Exception {
        long id = open("Qolgani yopiq", TournamentEntity.Visibility.PUBLIC).getId();

        mvc.perform(post("/t/" + id)).andExpect(status().isUnauthorized());
        mvc.perform(get("/t/" + id + "/participants")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/tournaments/" + id)).andExpect(status().isUnauthorized());
    }

    @Test
    void theStoreIsLinkedToOnceThereIsOne(CapturedOutput output) {
        long id = open("Do'kon", TournamentEntity.Visibility.PUBLIC).getId();

        assertThat(withStore("", id)).contains("Ilova hali do'konda yo'q").doesNotContain("o'rnating");
        assertThat(withStore("https://play.google.com/store/apps/details?id=a&hl=\"uz\"", id))
                .contains("<a href=\"https://play.google.com/store/apps/details?id=a&amp;hl=&quot;uz&quot;\">Uni o'rnating</a>")
                .contains(";S.browser_fallback_url=https%3A%2F%2Fplay.google.com%2Fstore%2Fapps%2Fdetails")
                .doesNotContain("do'konda yo'q");
        assertThat(output.getAll()).doesNotContain("is not a web address");

        // Somebody presses this, so it may not be just anything.
        assertThat(withStore("javascript:alert(1)", id))
                .contains("Ilova hali do'konda yo'q")
                .doesNotContain("javascript");
        assertThat(output.getAll()).contains("store-url is not a web address");
    }

    private String withStore(String url, long id) {
        AppProperties props = new Binder(ConfigurationPropertySources.from(new MapPropertySource(
                        "test", Map.<String, Object>of("wordbattle.app-links.store-url", url))))
                .bindOrCreate("wordbattle", AppProperties.class);
        return new TournamentLinkController(tournamentRepo, props)
                .tournament(String.valueOf(id), ANDROID, new MockHttpServletRequest())
                .getBody();
    }

    private TournamentEntity open(String name, TournamentEntity.Visibility visibility) {
        return tournaments.createByUser(organizerId, name, 4, visibility);
    }

    private String page(MockHttpServletRequestBuilder request) throws Exception {
        return mvc.perform(request)
                .andExpect(status().isOk())
                .andExpect(content().contentTypeCompatibleWith(MediaType.TEXT_HTML))
                .andExpect(content().encoding(StandardCharsets.UTF_8))
                .andReturn()
                .getResponse()
                .getContentAsString(StandardCharsets.UTF_8);
    }
}
