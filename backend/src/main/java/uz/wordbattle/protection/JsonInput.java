package uz.wordbattle.protection;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.core.StreamReadConstraints;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.lang.reflect.Type;
import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import org.springframework.boot.autoconfigure.jackson.Jackson2ObjectMapperBuilderCustomizer;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.MethodParameter;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpInputMessage;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.converter.HttpMessageConverter;
import org.springframework.http.converter.json.AbstractJackson2HttpMessageConverter;
import org.springframework.lang.NonNull;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.servlet.mvc.method.annotation.RequestBodyAdviceAdapter;
import uz.wordbattle.common.ApiException;

/** What the JSON somebody sends may look like, before any of it is taken for a request. */
@Configuration
public class JsonInput {

    private static final int MAX_STRING = 16 * 1024;
    private static final int MAX_NESTING = 32;
    private static final int MAX_NUMBER = 64;
    private static final int MAX_NAME = 256;

    /**
     * Far above anything the app sends, whose deepest message is an object in an
     * object, and far below what makes reading it expensive. Holds for the
     * socket's frames as well: there is one mapper.
     */
    @Bean
    Jackson2ObjectMapperBuilderCustomizer jsonLimits() {
        return builder -> builder.postConfigurer(mapper -> mapper.getFactory()
                .setStreamReadConstraints(StreamReadConstraints.builder()
                        .maxStringLength(MAX_STRING)
                        .maxNestingDepth(MAX_NESTING)
                        .maxNumberLength(MAX_NUMBER)
                        .maxNameLength(MAX_NAME)
                        .build()));
    }

    /** The answer to {@link BrokenText}, wherever it was found. */
    public static ApiException brokenText() {
        return ApiException.badRequest("bad_text", "Matnda ruxsat etilmagan belgi bor");
    }

    /** A socket frame, held to what the body of a request is. Null where the document is. */
    public static <T> T read(ObjectMapper mapper, String json, Class<T> type) throws IOException {
        try (var parser = mapper.createParser(json)) {
            if (BrokenText.in(parser)) throw brokenText();
        }
        return mapper.readValue(json, type);
    }

    /** Refuses {@link BrokenText} in the body of any request, so that no route has to think of it. */
    @RestControllerAdvice
    static class Bodies extends RequestBodyAdviceAdapter {

        private final ObjectMapper mapper;

        Bodies(ObjectMapper mapper) {
            this.mapper = mapper;
        }

        @Override
        public boolean supports(
                @NonNull MethodParameter parameter,
                @NonNull Type targetType,
                @NonNull Class<? extends HttpMessageConverter<?>> converterType) {
            return AbstractJackson2HttpMessageConverter.class.isAssignableFrom(converterType);
        }

        @Override
        @NonNull
        public HttpInputMessage beforeBodyRead(
                HttpInputMessage message,
                @NonNull MethodParameter parameter,
                @NonNull Type targetType,
                @NonNull Class<? extends HttpMessageConverter<?>> converterType)
                throws IOException {
            requireUnicode(message.getHeaders().getContentType());
            byte[] body = message.getBody().readAllBytes();
            try (var parser = mapper.createParser(body)) {
                if (BrokenText.in(parser)) throw brokenText();
            } catch (JsonProcessingException e) {
                // Not JSON, and about to be refused as such by the converter.
            }
            return new HttpInputMessage() {
                @Override
                @NonNull
                public InputStream getBody() {
                    return new ByteArrayInputStream(body);
                }

                @Override
                @NonNull
                public HttpHeaders getHeaders() {
                    return message.getHeaders();
                }
            };
        }

        /**
         * JSON is Unicode. Another charset is honoured by the converter all the
         * same, and in some of them the document reads differently from here.
         */
        private static void requireUnicode(MediaType type) {
            Charset charset = type == null ? null : type.getCharset();
            if (charset == null || charset.equals(StandardCharsets.US_ASCII) || charset.name().startsWith("UTF-")) {
                return;
            }
            throw new ApiException(
                    HttpStatus.UNSUPPORTED_MEDIA_TYPE,
                    "unsupported_media_type",
                    "So'rov formati qo'llab-quvvatlanmaydi");
        }
    }
}
