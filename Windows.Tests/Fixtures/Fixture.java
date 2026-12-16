package lab;

import android.app.Activity;
import android.content.Intent;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.os.Bundle;
import android.util.Log;
import android.view.KeyEvent;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

public final class Fixture extends Activity {
    private TextView status;

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        column.setPadding(4, 20, 4, 0);
        status = new TextView(this);
        status.setText("MIRRORMAN_QA_READY");
        column.addView(status);
        LinearLayout row = new LinearLayout(this);
        EditText composer = new EditText(this);
        composer.setId(getResources().getIdentifier("row_thread_composer_edittext", "id", getPackageName()));
        composer.setHint("QA composer");
        composer.setSingleLine();
        composer.setOnKeyListener((view, key, event) -> {
            if (key == KeyEvent.KEYCODE_ENTER && event.getAction() == KeyEvent.ACTION_DOWN) {
                mark(event.isShiftPressed() ? "MIRRORMAN_QA_SHIFT_ENTER" : "MIRRORMAN_QA_ENTER");
                return true;
            }
            return false;
        });
        row.addView(composer, new LinearLayout.LayoutParams(0, -2, 1));
        Button send = new Button(this);
        send.setId(getResources().getIdentifier("row_thread_composer_send_button", "id", getPackageName()));
        send.setText("Send");
        send.setOnClickListener(view -> mark("MIRRORMAN_QA_SEND_BUTTON"));
        row.addView(send);
        column.addView(row);
        Button audio = new Button(this);
        audio.setText("QA audio");
        audio.setOnClickListener(view -> new Thread(this::playAudio).start());
        column.addView(audio);
        setContentView(column);
        composer.requestFocus();

        if (getIntent().getBooleanExtra("qa_audio", false)) new Thread(this::playAudio).start();
        if (Intent.ACTION_SEND.equals(getIntent().getAction())) {
            android.net.Uri received = getIntent().getParcelableExtra(Intent.EXTRA_STREAM, android.net.Uri.class);
            if (received != null) {
                try (java.io.InputStream input = getContentResolver().openInputStream(received)) {
                    byte[] bytes = new byte[128];
                    mark(input.read(bytes) == 22 ? "MIRRORMAN_QA_SHARE_BYTES" : "MIRRORMAN_QA_SHARE_OTHER");
                } catch (Exception ignored) { mark("MIRRORMAN_QA_SHARE_ERROR"); }
            }
        }
    }

    private void mark(String marker) {
        status.setText(marker);
        Log.i("MirrorManQA", marker);
    }

    private void playAudio() {
        short[] pcm = new short[48000];
        for (int i=0; i<pcm.length; i++) pcm[i] = (short)(1200 * Math.sin(2 * Math.PI * 440 * i / pcm.length));
        AudioTrack track = new AudioTrack.Builder()
            .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build())
            .setAudioFormat(new AudioFormat.Builder().setSampleRate(48000).setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
            .setBufferSizeInBytes(pcm.length * 2).setTransferMode(AudioTrack.MODE_STREAM).build();
        track.play();
        for (int i=0; i<13; i++) track.write(pcm, 0, pcm.length);
        track.stop();
        track.release();
    }
}
