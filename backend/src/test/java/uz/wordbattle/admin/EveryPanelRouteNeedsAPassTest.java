package uz.wordbattle.admin;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.mock;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.request;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mock.web.MockFilterChain;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.web.bind.annotation.RequestMethod;
import org.springframework.web.servlet.mvc.method.annotation.RequestMappingHandlerMapping;
import uz.wordbattle.auth.AuthPrincipal;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;

/**
 * Every route of the panel there is, asked for with an administrator's session
 * alone. They are read off the controllers and not listed here, so that one added
 * tomorrow is asked for as well.
 */
@SpringBootTest
@AutoConfigureMockMvc
class EveryPanelRouteNeedsAPassTest {

    /** The way to a pass. One more of these is a decision, to be made here as well as in the filter. */
    private static final Set<String> THE_WAY_TO_ONE = Set.of(
            "GET /api/admin/second-factor",
            "POST /api/admin/second-factor/pass",
            "POST /api/admin/second-factor/set-up",
            "POST /api/admin/second-factor/confirm");

    private record Route(HttpMethod method, String path) {
        @Override
        public String toString() {
            return method + " " + path;
        }
    }

    @Autowired
    private MockMvc mvc;

    @Autowired
    @Qualifier("requestMappingHandlerMapping")
    private RequestMappingHandlerMapping mappings;

    @Autowired
    private PanelSession panel;

    @Autowired
    private JwtService jwt;

    @Autowired
    private UserRepository users;

    @Autowired
    private AdminSecondFactors secondFactors;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private JdbcTemplate jdbc;

    @AfterEach
    void signOut() {
        SecurityContextHolder.clearContext();
    }

    private List<Route> routes() {
        List<Route> routes = new ArrayList<>();
        mappings.getHandlerMethods().forEach((mapping, method) -> {
            boolean ofThePanel = method.getBeanType().getPackage().equals(AdminController.class.getPackage());
            for (String path : mapping.getPatternValues()) {
                assertThat(path.startsWith("/api/admin/"))
                        .as("%s, in %s", path, method.getBeanType().getSimpleName())
                        .isEqualTo(ofThePanel);
                if (!ofThePanel) continue;
                Set<RequestMethod> methods = mapping.getMethodsCondition().getMethods();
                assertThat(methods).as(path).isNotEmpty();
                for (RequestMethod one : methods) {
                    routes.add(new Route(one.asHttpMethod(), path.replaceAll("\\{[^}]*}", "999999")));
                }
            }
        });
        return routes;
    }

    private MockHttpServletResponse ask(Route route, HttpHeaders headers) throws Exception {
        return mvc.perform(request(route.method(), route.path())
                        .headers(headers)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{}"))
                .andReturn()
                .getResponse();
    }

    private String session(boolean admin) {
        long id = users.save(User.withoutProvider("Panel")).getId();
        if (admin) jdbc.update("update users set is_admin = true where id = ?", id);
        return jwt.issue(id, 0);
    }

    private static HttpHeaders alone(String session) {
        HttpHeaders headers = new HttpHeaders();
        headers.setBearerAuth(session);
        return headers;
    }

    @Test
    void aSessionAloneOpensNoneOfThem() throws Exception {
        // One whose second factor is set up, and one who has none yet.
        String ready = session(true);
        panel.of(ready);
        String notYet = session(true);
        List<Route> open = new ArrayList<>();
        List<Route> routes = routes();
        assertThat(routes).hasSizeGreaterThan(20);

        for (String session : List.of(ready, notYet)) {
            for (Route route : routes) {
                MockHttpServletResponse answer = ask(route, alone(session));
                if (answer.getContentAsString().contains("\"second_factor_required\"")) {
                    assertThat(answer.getStatus()).as("%s", route).isEqualTo(403);
                } else {
                    open.add(route);
                }
            }
        }

        assertThat(open.stream().map(Route::toString).collect(Collectors.toSet())).isEqualTo(THE_WAY_TO_ONE);
    }

    /** Which is what says that the ones above were refused for the lack of it. */
    @Test
    void withAPassEveryoneOfThemAnswersForItself() throws Exception {
        String admin = session(true);
        for (Route route : routes()) {
            assertThat(ask(route, panel.of(admin)).getContentAsString())
                    .as("%s", route)
                    .doesNotContain("second_factor_required")
                    .doesNotContain("\"forbidden\"");
        }
    }

    /** Nor is a player told there is such a thing as a second factor, or that somebody else has one. */
    @Test
    void aPlayerIsAnsweredAsBefore() throws Exception {
        String player = session(false);
        String admin = session(true);
        HttpHeaders withAnothersPass = alone(player);
        withAnothersPass.set(AdminAuthFilter.PASS_HEADER, panel.of(admin).getFirst(AdminAuthFilter.PASS_HEADER));

        for (Route route : routes()) {
            for (HttpHeaders headers : List.of(alone(player), withAnothersPass)) {
                MockHttpServletResponse answer = ask(route, headers);
                assertThat(answer.getStatus()).as("%s", route).isEqualTo(403);
                assertThat(mapper.readTree(answer.getContentAsString()).get("code").asText()).isEqualTo("forbidden");
            }
            assertThat(ask(route, new HttpHeaders()).getStatus()).as("%s", route).isEqualTo(401);
        }
    }

    @Test
    void anotherSpellingOfTheWayToOneIsNoWayRound() throws Exception {
        String admin = session(true);
        for (String path : List.of(
                "/api/admin/second-factor/",
                "/api/admin/second-factor/recovery-codes",
                "/api/admin/second-factor/../users",
                "/api/admin/second-factor/%2e%2e/users",
                "/api/admin/second-factor;/users",
                "/api/admin/second-factor%2f..%2fusers",
                "/api/admin//users")) {
            int status;
            try {
                status = ask(new Route(HttpMethod.GET, path), alone(admin)).getStatus();
            } catch (Exception rejected) {
                // By the firewall, before anything else had a look.
                continue;
            }
            assertThat(status).as(path).isIn(400, 403, 404);
        }
    }

    /** {@code wordbattle.admin.second-factor=false}, which is asked for by name and is no default. */
    @Test
    void switchedOffTheRoleIsEnough() throws Exception {
        long id = jwt.userIdFrom(session(true)).orElseThrow();
        for (boolean required : new boolean[] {true, false}) {
            AppProperties props = mock(AppProperties.class);
            given(props.admin()).willReturn(new AppProperties.Admin(
                    "", false, required, "", Duration.ofHours(12), Duration.ofHours(1)));
            SecurityContextHolder.getContext()
                    .setAuthentication(new UsernamePasswordAuthenticationToken(new AuthPrincipal(id), null, List.of()));
            MockFilterChain chain = new MockFilterChain();

            new AdminAuthFilter(users, secondFactors, mapper, props)
                    .doFilter(new MockHttpServletRequest("GET", "/api/admin/metrics"), new MockHttpServletResponse(), chain);

            assertThat(chain.getRequest() == null).isEqualTo(required);
            assertThat(SecurityContextHolder.getContext().getAuthentication().getAuthorities().toString())
                    .isEqualTo(required ? "[]" : "[ROLE_ADMIN]");
        }
    }
}
