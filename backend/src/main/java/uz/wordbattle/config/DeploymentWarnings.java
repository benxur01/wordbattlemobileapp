package uz.wordbattle.config;

import java.util.ArrayList;
import java.util.List;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.core.env.Environment;
import org.springframework.core.env.Profiles;
import org.springframework.stereotype.Component;

/**
 * Says out loud what a deployment may be getting wrong without anything
 * failing.
 *
 * <p>The guards beside this class refuse to start, because what they look for
 * is wrong on every production server there is. These two are not. {@code
 * FORWARD_HEADERS_STRATEGY=none} is the right answer for a server with nothing
 * in front of it and a shared sign-in limit for one behind a proxy, and the
 * server has no way of telling which of the two it is; a missing profile is a
 * laptop as often as a mistake. So they are said, once, and the operator who
 * does know decides.
 *
 * <p>From a runner rather than a constructor, so that they are the last thing a
 * start writes and not a line somewhere in the middle of it.
 */
@Component
public class DeploymentWarnings implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(DeploymentWarnings.class);

    private final Environment environment;
    private final String forwardHeadersStrategy;
    private final String databaseUrl;

    public DeploymentWarnings(
            Environment environment,
            @Value("${server.request.header.forwarded.strategy:}") String forwardHeadersStrategy,
            @Value("${spring.datasource.url:}") String databaseUrl) {
        this.environment = environment;
        this.forwardHeadersStrategy = forwardHeadersStrategy;
        this.databaseUrl = databaseUrl;
    }

    @Override
    public void run(ApplicationArguments args) {
        warnings(
                        environment.acceptsProfiles(Profiles.of(DatabasePasswordGuard.PRODUCTION_PROFILE)),
                        environment.getActiveProfiles().length > 0,
                        forwardHeadersStrategy,
                        databaseUrl)
                .forEach(log::warn);
    }

    static List<String> warnings(
            boolean production, boolean anyProfile, String forwardHeadersStrategy, String databaseUrl) {
        List<String> warnings = new ArrayList<>();
        if (production && readsTheTcpPeer(forwardHeadersStrategy)) {
            warnings.add("FORWARD_HEADERS_STRATEGY=none: agar server oldida reverse proxy yoki balanser tursa, "
                    + "hamma o'yinchi proxy'ning bitta manzilidan kelgan bo'lib ko'rinadi. Unda login, "
                    + "ro'yxatdan o'tish va parol tiklash cheklovi hammaga bitta bo'ladi — bir kishi qolgan "
                    + "hammaning kirishini to'sib qo'ya oladi. Bunday holda FORWARD_HEADERS_STRATEGY=native "
                    + "qiling va API portini faqat proxy'ga oching. Server oldida hech narsa bo'lmasa, none — "
                    + "to'g'ri qiymat.");
        }
        if (!anyProfile && isADeployedDatabase(databaseUrl)) {
            warnings.add("SPRING_PROFILES_ACTIVE berilmagan. Bu haqiqiy server bo'lsa, SPRING_PROFILES_ACTIVE=prod "
                    + "qiling: usiz namunaviy DB_PASSWORD, yoqilgan DEV_LOGIN_ENABLED va sozlanmagan pochta "
                    + "tekshirilmaydi, server ular bilan ham indamay ishlayveradi. Ishlab chiqish uchun bo'lsa, "
                    + "SPRING_PROFILES_ACTIVE=dev bu xabarni o'chiradi.");
        }
        return warnings;
    }

    private static boolean readsTheTcpPeer(String forwardHeadersStrategy) {
        return forwardHeadersStrategy == null
                || forwardHeadersStrategy.isBlank()
                || "none".equalsIgnoreCase(forwardHeadersStrategy.trim());
    }

    /**
     * The nearest thing there is to telling a deployment from a developer. The
     * suite runs on H2, and {@code ./mvnw spring-boot:run} on the PostgreSQL of
     * the same machine — neither is worth a warning on every start. What is left
     * is a database reached by name: compose's, or somebody's managed one.
     */
    private static boolean isADeployedDatabase(String databaseUrl) {
        return databaseUrl != null
                && databaseUrl.startsWith("jdbc:postgresql://")
                && !databaseUrl.matches("jdbc:postgresql://(localhost|127\\.0\\.0\\.1|\\[::1])(?=[:/]).*");
    }
}
