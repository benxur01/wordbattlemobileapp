package uz.wordbattle.config;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.boot.DefaultApplicationArguments;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.mock.env.MockEnvironment;

/**
 * Two settings that are right on one server and wrong on the next, so the
 * server speaks up and starts regardless. The other half of what is checked
 * here is the silence: a warning every developer sees on every start is one
 * nobody reads on the day it matters.
 */
@ExtendWith(OutputCaptureExtension.class)
class DeploymentWarningsTest {

    private static final String COMPOSE = "jdbc:postgresql://db:5432/wordbattle";
    private static final String LAPTOP = "jdbc:postgresql://localhost:5432/wordbattle";
    private static final String SUITE = "jdbc:h2:mem:wordbattle;MODE=PostgreSQL";

    /** The case the warning exists for: everybody behind the proxy on one allowance. */
    @Test
    void productionThatReadsNoForwardedAddressIsWarned() {
        assertThat(DeploymentWarnings.warnings(true, true, "none", COMPOSE))
                .singleElement()
                .asString()
                .contains("FORWARD_HEADERS_STRATEGY=native", "proxy");
        // What compose hands over for a variable set to nothing, and Spring's
        // own spelling of the value.
        assertThat(DeploymentWarnings.warnings(true, true, "", COMPOSE)).hasSize(1);
        assertThat(DeploymentWarnings.warnings(true, true, "NONE", COMPOSE)).hasSize(1);
    }

    @Test
    void productionBehindAConfiguredProxyIsNot() {
        assertThat(DeploymentWarnings.warnings(true, true, "native", COMPOSE)).isEmpty();
        assertThat(DeploymentWarnings.warnings(true, true, "framework", COMPOSE)).isEmpty();
    }

    /** No profile means none of the production guards has looked at anything. */
    @Test
    void aDeployedDatabaseWithNoProfileIsWarned() {
        assertThat(DeploymentWarnings.warnings(false, false, "none", COMPOSE))
                .singleElement()
                .asString()
                .contains("SPRING_PROFILES_ACTIVE=prod");
        assertThat(DeploymentWarnings.warnings(false, false, "none", "jdbc:postgresql://localhost.db.example.com/wb"))
                .hasSize(1);
    }

    @Test
    void developersAndTheSuiteAreLeftAlone() {
        assertThat(DeploymentWarnings.warnings(false, false, "none", LAPTOP)).isEmpty();
        assertThat(DeploymentWarnings.warnings(false, false, "none", "jdbc:postgresql://127.0.0.1/wordbattle"))
                .isEmpty();
        assertThat(DeploymentWarnings.warnings(false, false, "", SUITE)).isEmpty();
        assertThat(DeploymentWarnings.warnings(false, true, "none", COMPOSE)).as("a profile of their own").isEmpty();
    }

    /** Written where an operator will see it, and never thrown. */
    @Test
    void theWarningsReachTheLogAndTheServerStarts(CapturedOutput output) {
        MockEnvironment environment = new MockEnvironment();
        environment.setActiveProfiles("prod");

        new DeploymentWarnings(environment, "none", COMPOSE).run(new DefaultApplicationArguments());

        assertThat(output.getAll()).contains("WARN").contains("FORWARD_HEADERS_STRATEGY=none");
    }
}
