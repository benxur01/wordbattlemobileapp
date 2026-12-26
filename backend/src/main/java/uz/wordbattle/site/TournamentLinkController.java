package uz.wordbattle.site;

import jakarta.servlet.http.HttpServletRequest;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Pattern;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpHeaders;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.util.HtmlUtils;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.tournament.TournamentEntity;
import uz.wordbattle.tournament.TournamentRepository;

/**
 * What a shared tournament link ({@code https://<host>/t/<id>}) shows wherever
 * the app does not open it first: on a phone that has not got it, on one whose
 * Android has not verified the link — see {@link AssetLinksController} — and in
 * any browser that is not on Android. It used to be a 401 in JSON.
 *
 * <p>The page is for people nobody has asked who they are, and ids are easily
 * counted through. So it names a tournament only when that is {@code PUBLIC},
 * which anybody signed in can find in the list anyway, and never says who plays
 * in it. For a private one, a Global one, and one that was never there, it is
 * the same page with nothing on it to tell them apart.
 */
@RestController
public class TournamentLinkController {

    private static final Logger log = LoggerFactory.getLogger(TournamentLinkController.class);

    private static final String HTML = "text/html;charset=UTF-8";
    private static final String TEMPLATE = "site/tournament.html";

    /**
     * Nothing may run here, be loaded from anywhere, or put this page in a frame:
     * the tournament's name was typed by a stranger, and escaping it is not the
     * only thing that should stand between it and whoever opens the link.
     */
    private static final String CONTENT_SECURITY_POLICY = "default-src 'none'; style-src 'unsafe-inline'; "
            + "base-uri 'none'; form-action 'none'; frame-ancestors 'none'";

    private static final Pattern ID = Pattern.compile("[0-9]{1,18}");
    private static final Pattern HOST = Pattern.compile("[A-Za-z0-9.-]{1,253}");

    private final TournamentRepository tournaments;
    private final String storeUrl;

    public TournamentLinkController(TournamentRepository tournaments, AppProperties props) {
        this.tournaments = tournaments;
        this.storeUrl = webAddress(props.appLinks().storeUrl());
    }

    @GetMapping(value = "/t/{id}", produces = HTML)
    public ResponseEntity<String> tournament(
            @PathVariable("id") String id,
            @RequestHeader(value = HttpHeaders.USER_AGENT, defaultValue = "") String userAgent,
            HttpServletRequest request) {
        // Not a number is one more tournament that does not exist, and not an error.
        Long tournamentId = ID.matcher(id).matches() ? Long.valueOf(id) : null;
        String title = tournamentId == null
                ? "Word Battle turniri"
                : tournaments.findById(tournamentId)
                        .filter(tournament -> tournament.getVisibility() == TournamentEntity.Visibility.PUBLIC)
                        .map(tournament -> "«" + tournament.getName() + "» — Word Battle turniri")
                        .orElse("Word Battle turniri");
        String host = request.getServerName();
        boolean canOpen = tournamentId != null
                && HOST.matcher(host).matches()
                && userAgent.toLowerCase(Locale.ROOT).contains("android");

        String page = LegalController.render(TEMPLATE, Map.of(
                "{{OPEN}}", canOpen ? openInTheApp(host, tournamentId) : openOnAPhone(),
                "{{INSTALL}}", install()));
        return ResponseEntity.ok()
                .header("Content-Security-Policy", CONTENT_SECURITY_POLICY)
                .header("Referrer-Policy", "no-referrer")
                .header("X-Robots-Tag", "noindex")
                // Last, so that nothing in a name is taken for a place to fill in.
                .body(page.replace("{{TITLE}}", escaped(title)));
    }

    /**
     * The same link once more, addressed to the app. The browser is showing this
     * page already and would only load it again, so it is told what to open it
     * with, which works whether or not the link was ever verified. Where the app
     * is not installed after all, it goes to the store, or comes back here while
     * there is none to go to.
     */
    private String openInTheApp(String host, long id) {
        String elsewhere = storeUrl.isEmpty() ? "https://" + host + "/t/" + id : storeUrl;
        String link = "intent://" + host + "/t/" + id
                + "#Intent;scheme=https;package=" + AssetLinksController.PACKAGE_NAME
                + ";S.browser_fallback_url=" + URLEncoder.encode(elsewhere, StandardCharsets.UTF_8) + ";end";
        return "<p><a class=\"button\" href=\"" + escaped(link) + "\">Ilovada ochish</a></p>";
    }

    private static String openOnAPhone() {
        return "<p>Turnirni ko'rish uchun bu havolani Word Battle o'rnatilgan Android telefonda oching.</p>";
    }

    private String install() {
        return storeUrl.isEmpty()
                ? "<p class=\"meta\">Ilova hali do'konda yo'q. Chiqishi bilan o'rnatish havolasi shu sahifada paydo"
                        + " bo'ladi.</p>"
                : "<p>Ilova yo'qmi? <a href=\"" + escaped(storeUrl)
                        + "\">Uni o'rnating</a>, so'ng shu havolani qaytadan oching.</p>";
    }

    private static String escaped(String text) {
        return HtmlUtils.htmlEscape(text, StandardCharsets.UTF_8.name());
    }

    /** The configured address if a browser can go to it, and none at all otherwise: it becomes a link people press. */
    private static String webAddress(String configured) {
        String address = configured == null ? "" : configured.strip();
        if (address.isEmpty() || address.matches("(?i)https?://.+")) return address;
        log.warn("wordbattle.app-links.store-url is not a web address, so /t/<id> offers nothing to install");
        return "";
    }
}
