import "../popcorn.css";

function Kernel() {
  return (
    <g fill="#fff1b6" stroke="#bc782c" strokeWidth="1.4" strokeLinejoin="round">
      <path d="M-9 1C-14-5-8-10-4-8C-1-15 9-11 8-5C16-3 12 8 6 7C2 14-7 10-6 6Q-12 7-9 1Z" />
      <path d="M-4 0Q2-6 4 1Q0-1-2 5" fill="#ffcb55" stroke="none" />
    </g>
  );
}

export function Popcorn() {
  return (
    <svg className="cinema-popcorn" aria-hidden="true" viewBox="0 0 240 176" width="216" height="158">
      <ellipse cx="120" cy="160" rx="52" ry="6" fill="#64748b" opacity=".22" />
      {[[44, 90], [186, 47], [205, 111], [65, 31]].map(([x, y], i) => (
        <g key={x} transform={`translate(${x} ${y})`}>
          <path className="pop-spark" style={{ animationDelay: `${-i * .43}s` }}
            fill={i % 2 ? "#f6b642" : "#34c9a3"} d="M0-9Q1-1 7 0Q1 1 0 9Q-1 1-7 0Q-1-1 0-9" />
        </g>
      ))}
      <g className="pop-bucket">
        {[-1, 0, 1].map(i => (
          <g key={i} transform={`translate(${120 + i * 22} 83)`}>
            <g className="pop-kernel" style={{ animationDelay: `${-(i + 1) * .8}s` }}><Kernel /></g>
          </g>
        ))}
        {[[91,84],[106,76],[123,73],[141,77],[151,86],[107,87],[126,87]].map(([x,y], i) => (
          <g key={x} transform={`translate(${x} ${y}) rotate(${i * 77})`}><Kernel /></g>
        ))}
        <path d="M78 91H162L152 154Q152 159 146 159H94Q88 159 88 154Z" fill="#fff3d7" />
        <path fill="#ef5951" d="M78 91H90L98 159H89ZM102 91H114L115 159H107ZM126 91H138L133 159H125ZM150 91H162L151 159H142Z" />
        <path d="M78 91H162L152 154Q152 159 146 159H94Q88 159 88 154Z" fill="none" stroke="#862e38" strokeWidth="2" />
        <rect x="74" y="87" width="92" height="10" rx="5" fill="#ff7870" stroke="#862e38" strokeWidth="2" />
        <rect x="90" y="105" width="60" height="37" rx="18.5" fill="#fff3d7" />
        <g className="pop-eyes" fill="#33263a">
          <ellipse cx="107" cy="121" rx="3.3" ry="5" />
          <ellipse cx="133" cy="121" rx="3.3" ry="5" />
        </g>
        <path d="M115 125Q120 132 125 125" fill="none" stroke="#33263a" strokeWidth="2.6" strokeLinecap="round" />
        <path d="M100 128h5m30 0h5" stroke="#ffaca0" strokeWidth="4" strokeLinecap="round" />
      </g>
    </svg>
  );
}
