# BalatroCloudSaves
BalatroCloudSaves add a self-hosted cloud saves (works like saves in geometry dash).

### WARNING: Vide-coded mod
I make balatro mod fully using by AI, I'm java developer and I don't know lua and balatro modding well,
I play a lot of balatro with mods on phone, but transferring saves from phone to pc each time I want to play on pc 
is annoying, I'm not fan of vibe-codding, but also I don't wanna spend time learning lua and steamodded for making this mod,
and it looks like it works fine. If someone who knows lua and balatro modding well, fell free to fork or contact me for improving this mod,
I'm fully ready to take a backend part on me and implement any needed changes while someone is ready to maintain lua part of the mod.

## Mod Installation
1. Install [Steamodded](https://github.com/Steamodded/smods/wiki)
2. Download source code of this mod as zip file or clone it
3. Copy `BalatroCloudMod` folder to `C:\Users\[USER]\AppData\Roaming\Balatro\Mods`
4. Configure url in mod config

## Backend Installation
1. Install [Java 25+](https://www.azul.com/downloads/?version=java-25&package=jdk#zulu)
2. Open terminal in `BalatroCloudBackend` folder
3. Run command `./gradlew bootRun` (Linux/Mac) or `gradlew.bat bootRun` (Windows)
- (Optional) To change port edit `src/resources/application.properties` file
- (Optional) To build jar file run command `./gradlew bootJar` (Linux/Mac) or `gradlew.bat bootJar` (Windows), jar file will be located in `build/libs` folder

## Contacts
- Discord: playgamesgo