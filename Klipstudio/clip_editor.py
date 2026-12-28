#!/usr/bin/env python3
"""Cut and caption local videos within approved time ranges."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent
WORK = ROOT / ".work"
OUTPUT = ROOT / "output"
ILLUSTRATED_OUTPUT = ROOT / "output-animated"
SHORT_OUTPUT = ROOT / "output-30s"
MOTIVATION_OUTPUT = ROOT / "output-motivation"
CAMPAIGN_OUTPUT = ROOT / "output-campaign"
MOTION = ROOT / "motion"
MODELS = ROOT / "models"
MODEL = MODELS / "ggml-small.en-q5_1.bin"
if not MODEL.is_file():
    MODEL = MODELS / "ggml-base.en.bin"
FPS = 30
OPENING_SECONDS = 1.5
BANNED = {
    "part1": [("50:28", "56:40")],
    "part2": [],
    "allin": [("41:30", "43:30"), ("1:10:34", "1:22:49"), ("1:35:00", "1:36:32")],
}


def seconds(value):
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        result = float(value)
    elif isinstance(value, str) and re.fullmatch(r"(?:\d+:){0,2}\d+(?:\.\d+)?", value):
        result = 0.0
        for part in value.split(":"):
            result = 60 * result + float(part)
    else:
        raise ValueError(f"Error date: {value!r}")
    if not math.isfinite(result) or result < 0:
        raise ValueError(f"Error date: {value!r}")
    return result


def overlaps(start, end, blocked_start, blocked_end):
    return start < blocked_end and end > blocked_start


def validate(clip, duration=None):
    if not re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", clip["id"]):
        raise ValueError("The video identifier may contain letters, numbers and dash.")
    if not clip["description"].strip() or not clip["source"].strip():
        raise ValueError("Description and source mandatory.")
    ranges = []
    approved_total = 0
    for section in clip["sections"]:
        approved_start, approved_end = map(seconds, (section["start"], section["end"]))
        start = seconds(section.get("cut_start", approved_start))
        end = seconds(section.get("cut_end", approved_end))
        stop = seconds(section.get("stop_at", approved_end))
        if not approved_start <= start < end <= min(approved_end, stop):
            raise ValueError("Actual cut exceeds the approved section or stop at limit.")
        if duration is not None and approved_end > duration:
            raise ValueError("The section exceeds the end of the local video.")
        for lower, upper in BANNED.get(clip["video"], []):
            if overlaps(approved_start, approved_end, seconds(lower), seconds(upper)):
                raise ValueError(f"Overlapping with prohibited sections ({lower}–{upper}).")
        approved_total += approved_end - approved_start
        ranges.append((start, end))
    if not 30 <= approved_total <= 90:
        raise ValueError(f"Duration in the document {approved_total:g} sec, the allowed range is 30 - 90 seconds.")
    length = sum(end - start for start, end in ranges)
    if not 30 <= length <= 90:
        raise ValueError(f"Set length {length:g} sec, the allowed range is 30 - 90 seconds.")
    return ranges


def command(*args, **kwargs):
    return subprocess.run([str(arg) for arg in args], check=True, **kwargs)


def ffmpeg(*args):
    command("ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-y", *args)


def video_path(videos, key):
    filename = Path(videos[key])
    if filename.name != str(filename) or filename.suffix.lower() != ".mp4":
        raise ValueError("Only local MP4 filenames can be included in the video field.")
    for directory in (ROOT, ROOT / "input"):
        candidate = directory / filename
        if candidate.is_file():
            return candidate
    raise FileNotFoundError(f"Missing source: {filename}")


def transcribe(video, clip, model, threads, gpu, ranges=None):
    if not model.is_file():
        raise FileNotFoundError(f"I miss the English Whisper model: {model}")
    cache = ROOT / "transcripts" / clip["id"]
    cache.mkdir(parents=True, exist_ok=True)
    records = []
    source_stat, model_stat = video.stat(), model.stat()
    if ranges is None:
        ranges = [(seconds(section["start"]), seconds(section["end"])) for section in clip["sections"]]
    for index, (start, end) in enumerate(ranges, 1):
        signature = [video.name, source_stat.st_size, source_stat.st_mtime_ns,
                     str(model), model_stat.st_size, model_stat.st_mtime_ns, start, end, 1]
        stamp = hashlib.sha256(json.dumps(signature).encode()).hexdigest()[:12]
        destination = cache / f"{index}-{stamp}.json"
        if not destination.exists():
            print(f"Whisper · {clip['id']} · {index}. szakasz", flush=True)
            with tempfile.TemporaryDirectory(dir=WORK) as tmp:
                temp = Path(tmp)
                wav = temp / "audio.wav"
                ffmpeg("-ss", start, "-t", end - start, "-i", video,
                       "-vn", "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", wav)
                prefix = temp / "whisper"
                device = [] if gpu else ["-ng"]
                command("whisper-cli", "-m", model, "-f", wav, "-l", "en", "-oj",
                        "-of", prefix, *device, "-t", threads, "-ml", 65, "-sow", "-np")
                result = json.loads(prefix.with_suffix(".json").read_text())
                lines = []
                for item in result["transcription"]:
                    offsets = item["offsets"]
                    words = re.sub(r"\[(?:BLANK_AUDIO|SILENCE|INAUDIBLE)\]", "", item["text"],
                                   flags=re.IGNORECASE)
                    transcript = " ".join(words.split())
                    if transcript:
                        lines.append({"start": round(start + offsets["from"] / 1000, 3),
                                      "end": round(min(end, start + offsets["to"] / 1000), 3),
                                      "text": transcript})
                if not lines:
                    raise ValueError("Whisper couldn’t find a subtitle speech.")
                prefix.with_suffix(".json").write_text(json.dumps(lines, ensure_ascii=False, indent=2))
                prefix.with_suffix(".json").replace(destination)
        records.append(json.loads(destination.read_text()))
    return records


def short_caption_groups(text):
    groups = []
    words = []
    connecting_words = {"a", "an", "the", "of", "to", "and", "in", "for", "with", "my", "our"}
    for word in text.split():
        if words and (len(words) >= 3 or len(" ".join([*words, word])) > 22):
            split = len(words)
            while split > 2 and words[split - 1].casefold() in connecting_words:
                split -= 1
            groups.append(words[:split])
            words = words[split:]
        words.append(word)
        if len(words) >= 3 and word.endswith((".", "!", "?", ".”", '."')):
            groups.append(words)
            words = []
    if len(words) == 1 and groups and not groups[-1][-1].endswith((".", "!", "?")):
        groups[-1].extend(words)
    elif words:
        groups.append(words)
    return [" ".join(group) for group in groups]


def timed_captions(ranges, records):
    offset = 0
    timeline = []
    for (start, end), lines in zip(ranges, records, strict=True):
        for line in lines:
            first = max(start, line["start"])
            last = min(end, line["end"])
            if last <= first:
                continue
            groups = short_caption_groups(line["text"])
            weights = [len(re.sub(r"[^\w$%]", "", group)) + 2 * len(group.split())
                       for group in groups]
            total_weight = sum(weights)
            elapsed = 0
            for group, weight in zip(groups, weights, strict=True):
                left = first + (last - first) * elapsed / total_weight
                elapsed += weight
                right = first + (last - first) * elapsed / total_weight
                timeline.append((offset + left - start, offset + right - start, group))
        offset += end - start
    return timeline


def build_overlay(captions, length, temp, emphasis=None, headline=None):
    binary = WORK / "overlay"
    source = ROOT / "overlay.swift"
    if not binary.exists() or binary.stat().st_mtime < source.stat().st_mtime:
        compiled = temp / "overlay"
        command("swiftc", "-module-cache-path", WORK / "swift-cache", source, "-o", compiled)
        compiled.replace(binary)
    # The boundaries of the subtitles are adapted to the frames of the output video.
    cursor = 0
    states = []
    blank = ("", False, "")
    frame_count = math.ceil(length * FPS - 1e-6)
    for start, end, sentence in captions:
        first = max(cursor, round(start * FPS))
        last = min(frame_count, round(end * FPS))
        if last <= first:
            continue
        if first > cursor:
            states.append((first - cursor, blank))
        highlight = ""
        if emphasis:
            for word in emphasis:
                if re.search(rf"(?<!\w){re.escape(word)}(?!\w)", sentence, re.IGNORECASE):
                    highlight = word
                    break
        accent = emphasis is None and first < round(OPENING_SECONDS * FPS)
        states.append((last - first, (sentence, accent, highlight)))
        cursor = last
    if cursor < frame_count:
        states.append((frame_count - cursor, blank))
    layers = []
    cursor = 0
    for frames, state in states:
        visible = max(0, min(frames, FPS * 4 - cursor)) if headline else 0
        if visible:
            layers.append((visible, (*state, headline)))
        if visible < frames:
            layers.append((frames - visible, (*state, "" if headline else None)))
        cursor += frames
    states = layers
    images = {state: f"text-{index:04d}.png"
              for index, state in enumerate(dict.fromkeys(state for _, state in states))}
    spec = temp / "overlay.json"
    spec.write_text(json.dumps([{"path": str(temp / image), "accent": accent, "caption": caption,
                                 "headline": title, "highlight": highlight, "shortStyle": emphasis is not None}
                                for (caption, accent, highlight, title), image in images.items()], ensure_ascii=False))
    command(binary, spec)
    concat = temp / "overlay.ffconcat"
    with concat.open("w") as stream:
        stream.write("ffconcat version 1.0\n")
        for frames, layer in states:
            stream.write(f"file {images[layer]}\noption framerate {FPS}\nduration {frames / FPS:.9f}\n")
        stream.write(f"file {images[states[-1][1]]}\noption framerate {FPS}\n")
    return concat


def crop_filter(section, section_length):
    center = float(section.get("center", 0.5))
    changes = [(seconds(item["at"]), float(item["center"]), seconds(item.get("pan_seconds", 0)))
               for item in section.get("reframes", [])]
    if not all(0 <= point <= 1 for point in [center, *(point for _, point, _ in changes)]):
        raise ValueError("The value of the center between 0 and 1.")
    position = f"{center:g}"
    previous_end = 0
    for time, point, pan in changes:
        if not 0 < time < section_length or time < previous_end or time + pan > section_length:
            raise ValueError("Reframes dates are increasing and cannot overlap.")
        target = f"{point:g}"
        if pan:
            fraction = f"clip((t-{time:g})/{pan:g},0,1)"
            target = f"lerp({center:g},{point:g},{fraction})"
        position = f"if(gte(t,{time:g}),{target},{position})"
        previous_end = time + pan
        center = point
    zoom = float(section.get("zoom", 1))
    if not 1 <= zoom <= 1.35:
        raise ValueError("The value of zoom between 1 and 1.35.")
    return (f"crop=w='trunc(min(iw,ih*9/16)/{zoom:g}/2)*2':"
            f"h='trunc(min(ih,iw*16/9)/{zoom:g}/2)*2':"
            f"x='max(0,min(iw-ow,iw*({position})-ow/2))':y='(ih-oh)/2',scale=1080:1920,setsar=1")



def interpolate_frames(points):
    expression = f"{points[-1][1]:.6f}"
    for (first, left), (last, right) in reversed(list(zip(points, points[1:]))):
        value = f"{left:.6f}"
        if left != right:
            value = f"lerp({left:.6f},{right:.6f},clip((n-{first})/{last-first},0,1))"
        expression = f"if(lt(n,{last}),{value},{expression})"
    return expression


def tracked_crop_filter(section):
    shots = section["framing"]
    if not shots or shots[0]["frame"] != 0:
        raise ValueError("The cut-off per snitten should begin at the zero-frame.")
    x = interpolate_frames(shots[0]["centers"])
    y = f"{shots[0]['top']:.6f}"
    for shot in shots[1:]:
        frame = shot["frame"]
        x = f"if(gte(n,{frame}),{interpolate_frames(shot['centers'])},{x})"
        y = f"if(gte(n,{frame}),{shot['top']:.6f},{y})"
    zoom = float(section.get("zoom", 1))
    # The extension of the upper edge provides space for very narrow source images.
    # When cutting other snitt, the additional edge remains outside the output image.
    top_border = max(0, math.ceil(-min(shot["top"] for shot in shots) * 4096 / 2) * 2)
    bottom_border = section.get("bottom_border", 0)
    border = top_border + bottom_border
    extended = (f"pad=iw:ih+{border}:0:{top_border},"
                f"fillborders=top={top_border}:mode=smear,") if border else ""
    if bottom_border:
        extended += f"fillborders=bottom={bottom_border}:mode=mirror,"
    natural_height = f"(ih-{border})"
    return (f"{extended}crop=w='trunc(min(iw,{natural_height}*9/16)/{zoom:g}/2)*2':"
            f"h='trunc(min({natural_height},iw*16/9)/{zoom:g}/2)*2':"
            f"x='clip(iw*({x})-ow/2,0,iw-ow)':"
            f"y='clip({top_border}+{natural_height}*({y}),0,ih-oh)',scale=1080:1920,setsar=1")


def short_section_filters(index, section, frames, joins):
    crop = tracked_crop_filter(section) if "framing" in section else crop_filter(section, frames / FPS)
    picture = f"setpts=PTS-STARTPTS,fps={FPS}:round=near,{crop}"
    if section.get("bottom_border"):
        # Blur the extended strip so that the source's bottom row does not become a visible streak.
        lower_edge = 2 * math.floor((1 - section["framing"][0]["top"]) * section.get("zoom", 1) * 960)
        picture += (
            f",split[original{index}][extension{index}];"
            f"[extension{index}]crop=iw:ih-{lower_edge}:0:{lower_edge},"
            f"scale=72:36,gblur=sigma=5,scale=1080:{1920 - lower_edge}[soft{index}];"
            f"[original{index}][soft{index}]overlay=0:{lower_edge}"
        )
    drops = section.get("suppress_frames", [])
    if drops:
        discarded = "+".join(f"between(n,{first},{last})" for first, last in drops)
        picture += f",select='not({discarded})',fps={FPS}:start_time=0:round=near"
    # Video and sound meet at a pre-measured frame boundary.
    picture += f",tpad=stop_mode=clone:stop=8,trim=end_frame={frames},settb=1/{FPS},setpts=N"
    duration = frames / FPS
    sound = f"asetpts=PTS-STARTPTS,apad,atrim=duration={duration:.9f}"
    if index:
        sound += ",afade=t=in:st=0:d=0.005"
    if index < joins:
        sound += f",afade=t=out:st={duration-0.005:.9f}:d=0.005"
    return [f"[{index}:v]{picture}[v{index}]", f"[{index}:a]{sound}[a{index}]"]


def build_illustrations(cues, length, temp):
    previous_end = OPENING_SECONDS
    for cue in cues:
        start = seconds(cue["start"])
        duration = seconds(cue["duration"])
        if start < previous_end or duration < 0.5 or start + duration > length:
            raise ValueError("The duration of the illustration passes through or outside the client.")
        stock = cue.get("stock")
        value = cue.get("value")
        if bool(stock) == bool(value):
            raise ValueError("For a cut, you need stock recording or priority text.")
        if stock and (not re.fullmatch(r"[a-z-]+", stock) or
                      not (MOTION / "stock" / f"{stock}.mp4").is_file()):
            raise ValueError(f"Missing stock recording: {stock}.")
        previous_end = start + duration
    spec = temp / "motion.json"
    spec.write_text(json.dumps({"directory": str(temp), "cues": cues}, ensure_ascii=False))
    command("node", MOTION / "render.mjs", spec)
    return [temp / f"motion-{index}.mp4" for index in range(len(cues))]


def render(video, clip, ranges, records, cues=None, short_style=False, destination=None):
    length = sum(end - start for start, end in ranges)
    captions = timed_captions(ranges, records)
    if not captions:
        raise ValueError("There is no timed English subtitles in the cut.")
    output = destination or (SHORT_OUTPUT if short_style else ILLUSTRATED_OUTPUT if cues else OUTPUT)
    folder = output / clip["id"]
    folder.mkdir(parents=True, exist_ok=True)
    print(f"Video · {clip['id']} · {length:g} mp", flush=True)
    with tempfile.TemporaryDirectory(dir=WORK) as tmp:
        temp = Path(tmp)
        emphasis = clip.get("emphasis", []) if short_style else None
        overlay = build_overlay(captions, length, temp, emphasis, clip.get("headline"))
        plates = build_illustrations(cues, length, temp) if cues else []
        inputs = []
        filters = []
        pairs = []
        elapsed = 0.0
        complete_frames = 0
        for index, ((start, end), section) in enumerate(zip(ranges, clip["sections"], strict=True)):
            inputs += ["-ss", start, "-t", end - start, "-i", video]
            if short_style:
                elapsed += end - start
                next_frame = round(elapsed * FPS)
                filters += short_section_filters(index, section, next_frame - complete_frames, len(ranges) - 1)
                complete_frames = next_frame
            else:
                crop = crop_filter(section, end - start)
                filters += [
                    f"[{index}:v]setpts=PTS-STARTPTS,{crop},fps={FPS}[v{index}]",
                    f"[{index}:a]asetpts=PTS-STARTPTS[a{index}]",
                ]
            pairs.append(f"[v{index}][a{index}]")
        if short_style:
            timing = "".join(f"[v{i}]" for i in range(len(pairs)))
            filters.append(f"{timing}concat=n={len(pairs)}:v=1:a=0[base]")
            timing = "".join(f"[a{i}]" for i in range(len(pairs)))
            filters.append(f"{timing}concat=n={len(pairs)}:v=0:a=1[audio]")
        else:
            filters.append("".join(pairs) + f"concat=n={len(pairs)}:v=1:a=1[base][audio]")
        overlay_input = len(pairs)
        base = "base"
        for index, (cue, plate) in enumerate(zip(cues or [], plates, strict=True), 1):
            inputs += ["-i", plate]
            start = round(cue["start"] * FPS) / FPS
            duration = round(cue["duration"] * FPS) / FPS
            fade = 3 / FPS
            filters.append(
                f"[{overlay_input + index - 1}:v]scale=1080:1920,format=yuva420p,"
                f"fade=t=in:st=0:d={fade:.6f}:alpha=1,"
                f"fade=t=out:st={duration - fade:.6f}:d={fade:.6f}:alpha=1,"
                f"setpts=PTS-STARTPTS+{start:.6f}/TB[art{index}]")
            filters.append(
                f"[{base}][art{index}]overlay=format=yuv420:eof_action=pass:repeatlast=0[artbase{index}]")
            base = f"artbase{index}"
        # The inscription layer is inserted after the input of illustrations.
        caption_input = overlay_input + len(plates)
        filters.append(f"[{base}][{caption_input}:v]overlay=format=yuv420[out]")
        movie = temp / "clip.mp4"
        ffmpeg(*inputs, "-f", "concat", "-safe", "0", "-i", overlay,
               "-filter_complex", ";".join(filters), "-map", "[out]", "-map", "[audio]",
               "-t", length, "-c:v", "libx264", "-preset", "veryfast", "-crf", "20",
               "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart", movie)
        info = command("ffprobe", "-v", "error", "-show_entries",
                       "stream=codec_type,width,height:format=duration", "-of", "json",
                       movie, capture_output=True, text=True)
        probe = json.loads(info.stdout)
        size = [(stream["width"], stream["height"]) for stream in probe["streams"]
                if stream["codec_type"] == "video"]
        if size != [(1080, 1920)] or not any(
            stream["codec_type"] == "audio" for stream in probe["streams"]
        ):
            raise ValueError("The image size or audio band of the ordered file is defective.")
        actual_length = float(probe["format"]["duration"])
        if not 30 <= actual_length <= 90 or abs(actual_length - length) > 0.1:
            raise ValueError(f"The length of the ordered file is different from that specified ({actual_length:g} mp).")
        lines = [clip["description"], "", f"Source file  {video.name}",
                 f"Source of selection  {clip['source']}"]
        lines += [f"{i}. szakasz  {start:.3f}–{end:.3f} mp in source video"
                  for i, (start, end) in enumerate(ranges, 1)]
        for note in clip.get("camera_notes", []):
            lines.append(f"Image control  {note}")
        if cues:
            sources = json.loads((MOTION / "stock" / "sources.json").read_text())
            credits = ["Matching stock recordings Mixkit Stock Video Free License",
                       "https://mixkit.co/license/modal/videoFree/", ""]
            lines += ["", "Motion graphic and illustrative incisions"]
            for cue in cues:
                start = cue["start"]
                stock = cue.get("stock")
                label = stock if stock else cue["value"]
                lines.append(f"{start:.2f}–{start + cue['duration']:.2f} mp  {label}")
                if stock:
                    credits.append(f"{stock}  {sources[stock]}")
            (folder / "animacio-licenc.txt").write_text("\n".join(credits) + "\n")
        lines += ["", "Pre-disclosure control is required. Look at the image of English "
                  "Subtitles by DramaFever."]
        metadata = temp / "leiras.txt"
        metadata.write_text("\n".join(lines) + "\n")
        movie.replace(folder / "clip.mp4")
        metadata.replace(folder / "leiras.txt")


def storyboard(video, clip, ranges):
    folder = ROOT / "review" / clip["id"]
    folder.mkdir(parents=True, exist_ok=True)
    for index, (start, end) in enumerate(ranges, 1):
        with tempfile.TemporaryDirectory(dir=WORK) as tmp:
            temp = Path(tmp)
            detector = "scale=320:180,select='eq(n,0)+gt(scene,0.22)'"
            ffmpeg("-ss", start, "-t", end - start, "-i", video, "-an", "-vf", detector,
                   "-fps_mode", "passthrough", "-enc_time_base", "1:1000", "-frame_pts", "1",
                   temp / "%08d.jpg")
            shots = sorted(temp.glob("*.jpg"))
            if not shots:
                raise ValueError("Image not taken for camera check.")
            rows = math.ceil(len(shots) / 4)
            names = temp / "shots.ffconcat"
            names.write_text("ffconcat version 1.0\n" +
                             "".join(f"file {shot.name}\n" for shot in shots))
            ffmpeg("-f", "concat", "-safe", "0", "-i", names,
                   "-vf", f"tile=4x{rows}:padding=4:margin=4",
                   "-frames:v", "1", "-update", "1", folder / f"{index}.jpg")
            notes = [
                "Possible changes in camera. Pictures follow each other from left to right, line by row.",
                "Number / beginning of section / front of source video (mp)",
            ]
            for number, shot in enumerate(shots, 1):
                relative = int(shot.stem) / 1000
                notes.append(f"{number:02d} / {relative:7.3f} / {start + relative:8.3f}")
            (folder / f"{index}.txt").write_text("\n".join(notes) + "\n")
    print(folder)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("list", "transcribe", "storyboard", "render"))
    parser.add_argument("ids", nargs="*", help="One or more clip IDs, or all")
    parser.add_argument("--model", type=Path, default=MODEL)
    parser.add_argument("--threads", type=int, default=6)
    parser.add_argument("--gpu", action="store_true", help="Allowing Apple Metal Acceleration")
    profiles = parser.add_mutually_exclusive_group()
    profiles.add_argument("--illustrated", action="store_true", help="Animated version in the output animalt folder")
    profiles.add_argument("--short30", action="store_true", help="Short interview cut in the output-30s folder")
    profiles.add_argument("--motivation", action="store_true", help="Motive clips for output motivations")
    profiles.add_argument("--campaign", action="store_true", help="Clips cut from the campaign list into the output-campany folder")
    args = parser.parse_args()
    if args.illustrated and args.action != "render":
        parser.error("The --illustrated switch can be used with the render command.")
    illustrated = json.loads((MOTION / "cues.json").read_text()) if args.illustrated else {}
    if args.campaign:
        filename, destination = "clips-campaign.json", CAMPAIGN_OUTPUT
    elif args.motivation:
        filename, destination = "clips-motivation.json", MOTIVATION_OUTPUT
    else:
        filename = "clips-30.json" if args.short30 else "clips.json"
        destination = None
    config = json.loads((ROOT / filename).read_text())
    clips = {item["id"]: item for item in config["clips"]}
    if len(clips) != len(config["clips"]):
        parser.error("Clips.json contains a repetitive video identifier.")
    ids = list(clips) if args.ids == ["all"] or args.action == "list" and not args.ids else args.ids
    if not ids or any(name not in clips for name in ids):
        parser.error("Enter an existing video identifier or all value.")
    WORK.mkdir(exist_ok=True)
    failed = False
    for name in ids:
        clip = clips[name]
        try:
            video = video_path(config["videos"], clip["video"])
            duration = float(command("ffprobe", "-v", "error", "-show_entries", "format=duration",
                                     "-of", "csv=p=0", video, capture_output=True, text=True).stdout)
            ranges = validate(clip, duration)
            hold = clip.get("review_hold")
            if args.action == "list":
                status = f" · pending: {hold}" if hold else ""
                print(f"{name:<28} {sum(end - start for start, end in ranges):6g} s{status}", flush=True)
            elif args.action == "render" and hold:
                raise ValueError(f"Editorial decision required. {hold}")
            elif args.action == "storyboard":
                storyboard(video, clip, ranges)
            else:
                render_ranges = ranges if args.action == "render" else None
                records = transcribe(video, clip, args.model.resolve(), args.threads, args.gpu, render_ranges)
                if args.action == "render":
                    if args.illustrated and not illustrated.get(name):
                        raise ValueError("This video does not have an illustration.")
                    render(video, clip, ranges, records, illustrated.get(name),
                           args.short30 or args.motivation or args.campaign, destination)
        except (ValueError, KeyError, OSError, subprocess.CalledProcessError) as error:
            print(f"{name}: {error}", file=sys.stderr, flush=True)
            failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
