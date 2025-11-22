package me.playgamesgo.balatrocloudbackend;

import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.Comparator;
import java.util.stream.Stream;

@RestController
@RequestMapping("/")
public final class RootEndpoint {

    @PostMapping(path = "{save}")
    public ResponseEntity<?> uploadSave(
            @PathVariable String save,
            @RequestParam(value = "file", required = false) MultipartFile file,
            HttpServletRequest request) {

        byte[] data;
        String originalName;

        try {
            if (file != null && !file.isEmpty()) {
                data = file.getBytes();
                originalName = file.getOriginalFilename();
            } else {
                data = request.getInputStream().readAllBytes();
                originalName = request.getHeader("X-Filename");
                if (originalName == null || originalName.isBlank()) {
                    originalName = save + ".zip";
                }
            }

            if (data.length == 0) return ResponseEntity.badRequest().body("File is missing or empty");

            Path targetDir = Paths.get("data", "saves", save);
            Files.createDirectories(targetDir);

            String safeName = Paths.get(originalName).getFileName().toString();
            Path target = targetDir.resolve(safeName);

            Files.write(target, data);
        } catch (IOException e) {
            return ResponseEntity.status(500).body("Failed to save file: " + e.getMessage());
        }

        return ResponseEntity.ok("File uploaded successfully");
    }

    @GetMapping(path = "{save}/{filename}", produces = MediaType.APPLICATION_OCTET_STREAM_VALUE)
    public ResponseEntity<byte[]> downloadSave(@PathVariable String save, @PathVariable String filename) {
        try {
            String safeName = Paths.get(filename).getFileName().toString();
            Path filePath = Paths.get("data", "saves", save, safeName);

            if (Files.notExists(filePath) || Files.isDirectory(filePath)) {
                return ResponseEntity.status(404).body(null);
            }

            byte[] fileBytes = Files.readAllBytes(filePath);
            HttpHeaders headers = new HttpHeaders();
            headers.add(HttpHeaders.CONTENT_DISPOSITION, "attachment; filename=\"" + safeName + "\"");
            headers.setContentLength(fileBytes.length);

            return ResponseEntity.ok()
                    .headers(headers)
                    .contentType(MediaType.APPLICATION_OCTET_STREAM)
                    .body(fileBytes);
        } catch (IOException e) {
            return ResponseEntity.status(500).body(null);
        }
    }

    @PatchMapping("{save}")
    public ResponseEntity<?> listSaveFiles(@PathVariable String save) {
        Path dir = Paths.get("data", "saves", save);
        if (Files.notExists(dir) || !Files.isDirectory(dir)) {
            return ResponseEntity.status(404).body("Save not found");
        }

        try (Stream<Path> files = Files.list(dir)) {
            var fileList = files
                    .filter(Files::isRegularFile)
                    .map(path -> path.getFileName().toString())
                    .toList();
            return ResponseEntity.ok(fileList);
        } catch (IOException e) {
            return ResponseEntity.status(500).body("Failed to list files: " + e.getMessage());
        }
    }

    @DeleteMapping("{save}")
    public ResponseEntity<?> deleteSave(@PathVariable String save) {
        Path dir = Paths.get("data", "saves", save);
        if (Files.notExists(dir)) {
            return ResponseEntity.status(404).body("Save not found");
        }

        try (Stream<Path> walk = Files.walk(dir)) {
            walk.sorted(Comparator.reverseOrder())
                    .map(Path::toFile)
                    .forEach(File::delete);
        } catch (IOException e) {
            return ResponseEntity.status(500).body("Failed to delete save: " + e.getMessage());
        }

        return ResponseEntity.ok("Save deleted successfully");
    }
}