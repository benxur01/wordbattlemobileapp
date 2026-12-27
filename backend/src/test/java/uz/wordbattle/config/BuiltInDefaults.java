package uz.wordbattle.config;

import java.util.Map;
import org.springframework.boot.context.properties.bind.Binder;
import org.springframework.boot.context.properties.source.MapConfigurationPropertySource;

/** The defaults baked into {@link AppProperties}, for a test that builds one by hand and is about something else. */
public final class BuiltInDefaults {

    private BuiltInDefaults() {}

    public static AppProperties.Protection protection() {
        return new Binder(new MapConfigurationPropertySource(Map.of()))
                .bindOrCreate("wordbattle.protection", AppProperties.Protection.class);
    }
}
